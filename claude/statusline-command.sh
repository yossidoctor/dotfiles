#!/bin/bash
input=$(cat)

. "$(dirname "$0")/statusline-lib.sh"

eval "$(printf '%s' "$input" | jq -r '
def s(v): (v // "") | if type == "string" then . else tostring end;
def pct(v): v | if type == "number" then (round | tostring) else "" end;
def epoch(v): v | if type == "number" then (floor | tostring) else "0" end;
"model=" + (s(.model.display_name) | @sh),
"effort=" + (s(.effort.level) | @sh),
"used_pct=" + (pct(.context_window.used_percentage) | @sh),
"permission_mode=" + (s(.permission_mode) | @sh),
"cache_cold=" + ((if .prompt_cache.warm == false then "1" else "" end) | @sh),
"live5=" + (pct(.rate_limits.five_hour.used_percentage) | @sh),
"live5_reset=" + (epoch(.rate_limits.five_hour.resets_at) | @sh),
"live7=" + (pct(.rate_limits.seven_day.used_percentage) | @sh),
"live7_reset=" + (epoch(.rate_limits.seven_day.resets_at) | @sh)
' 2>/dev/null)"
: "${model=}" "${effort=}" "${used_pct=}" "${permission_mode=}" "${cache_cold=}"
: "${live5=}" "${live5_reset=0}" "${live7=}" "${live7_reset=0}"
model=${model/ context)/)}
now=$(date +%s)

cols=${COLUMNS:-0}
if [ "$cols" -eq 0 ] || [ "$cols" -ge 70 ]; then form=bars
elif [ "$cols" -ge 50 ]; then form=glyph
elif [ "$cols" -ge 38 ]; then form=bare
else form=tight
fi

countdown() {
  local left=$(( $1 - now ))
  [ "$left" -lt 0 ] && left=0
  if [ "$left" -ge 86400 ]; then
    printf '%dd%02dh' "$(( left / 86400 ))" "$(( left % 86400 / 3600 ))"
  else
    printf '%dh%02dm' "$(( left / 3600 ))" "$(( left % 3600 / 60 ))"
  fi
}

fade() {
  local esc="$1" keep="${2:-33}" bg_r=30 bg_g=30 bg_b=46
  local rgb=${esc#*38;2;}; rgb=${rgb%m}
  local r=${rgb%%;*} rest=${rgb#*;} g b
  g=${rest%%;*}; b=${rest#*;}
  printf '\\033[38;2;%s;%s;%sm' \
    "$(( (r * keep + bg_r * (100 - keep)) / 100 ))" \
    "$(( (g * keep + bg_g * (100 - keep)) / 100 ))" \
    "$(( (b * keep + bg_b * (100 - keep)) / 100 ))"
}

# Indexed by fill count, not sliced from a string: substring expansion counts
# bytes under a C/POSIX locale, and these glyphs are three bytes each.
bar_filled=('' '▰' '▰▰' '▰▰▰' '▰▰▰▰' '▰▰▰▰▰')
bar_empty=('' '▱' '▱▱' '▱▱▱' '▱▱▱▱' '▱▱▱▱▱')

bar() {
  local pct="$1" fill_color="$2" track_color="$3" width=5
  [ "$pct" -gt 100 ] && pct=100
  [ "$pct" -lt 0 ] && pct=0
  local filled=$(( (pct * width + 50) / 100 ))
  printf '%s%s%s%s%s' "$fill_color" "${bar_filled[filled]}" \
    "$track_color" "${bar_empty[width - filled]}" "$c_off"
}

# ── claude section ───────────────────────────────────────────
claude_section=""
field_sep="${c_muted} · ${c_off}"

cswap_state="$HOME/.claude-swap-backup/sequence.json"

if [ -n "$model" ]; then
  claude_section+="${claude_section:+ }${c_identity}${model}${c_off}"
fi

if [ -n "$used_pct" ]; then
  case "$model" in
    *Sonnet*|*sonnet*) warm_start=45; bold_start=65; alarm=80 ;;
    *)                 warm_start=$ctx_warm_default; bold_start=$ctx_bold_default; alarm=50 ;;
  esac
  ctx_color=$(ramp_color "$used_pct" "$warm_start" "$bold_start" "" "$alarm")
  if [ "$used_pct" -ge "$alarm" ]; then
    read -r a_r a_g a_b <<<"$(alarm_rgb "$used_pct" "$alarm")"
    cap="\\033[38;2;${a_r};${a_g};${a_b}m"
    ctx_str="${cap}\\0356\\0202\\0266${c_off}${ctx_color}${used_pct}%${c_off}${cap}\\0356\\0202\\0264${c_off}"
  else
    ctx_str="${ctx_color}${used_pct}%${c_off}"
  fi
  [ -n "$cache_cold" ] && ctx_str="${c_muted}∘${c_off}${ctx_str}"
  claude_section+="${claude_section:+$field_sep}${ctx_str}"
fi

if [ -n "$effort" ]; then
  claude_section+="${claude_section:+$field_sep}${c_muted}$(effort_label "$effort")${c_off}"
fi

case "$permission_mode" in
  bypassPermissions) claude_section+="${claude_section:+  }${c_err}bypass${c_off}" ;;
esac

# ── account rows ─────────────────────────────────────────────
# Each row opens with a color escape so it never begins with whitespace, which
# the renderer trims — that pulled the inactive rows a column left of the active one.
account_lines=()
any_stale=0

meter_bodies=()
meter_cds=()
meter_cd_colors=()
add_meter() {
  local name="$1" pct="$2" resets="$3"
  [ "$pct" -lt 0 ] && return
  local color; color=$(ramp_color "$pct" 40 70 muted)
  if [ "$is_active" = true ]; then
    [ "$color" = "$c_muted" ] && color="$c_active"
  else
    color=$(fade "$color")
  fi
  local body
  case "$form" in
    bars)  body="${label}${name}${c_off} $(bar "$pct" "$track" "$empty")  ${color}$(printf '%3d%%' "$pct")${c_off}" ;;
    glyph) body="${label}${name}${c_off} ${color}$(glyph_for_pct "$pct" "$empty")$(printf '%2d%%' "$pct")${c_off}" ;;
    *)     body="${color}$(glyph_for_pct "$pct" "$empty")$(printf '%2d%%' "$pct")${c_off}" ;;
  esac
  local cd=""
  [ "$form" != tight ] && [ "$resets" -gt 0 ] && cd=$(countdown "$resets")
  meter_bodies+=("$body")
  meter_cds+=("$cd")
  meter_cd_colors+=("$(fade "$label" 70)")
}

join_meters() {
  local sep=" " cd_width=6 i last=$(( ${#meter_bodies[@]} - 1 )) out="" cd slot
  case "$form" in
    bars)  sep="  " ;;
    tight) cd_width=0 ;;
  esac
  for i in "${!meter_bodies[@]}"; do
    out+="${meter_bodies[i]}"
    cd=${meter_cds[i]}
    slot=$(( cd_width + 1 ))
    if [ -n "$cd" ]; then
      out+=" ${meter_cd_colors[i]}${cd}${c_off}"
      slot=$(( slot - 1 - ${#cd} ))
    fi
    if [ "$i" -lt "$last" ]; then
      [ "$cd_width" -gt 0 ] && out+=$(printf '%*s' "$slot" '')
      out+="$sep"
    fi
  done
  printf '%s' "$out"
}

render_row() {
  local email="$1" stale="$2"
  local marker="${c_off} " label="$c_dim" track="$c_dim" empty="$c_darkest"
  if [ "$is_active" = true ]; then
    label="$c_active"; track="$c_track"; empty="$c_surface"
    [ -n "$email" ] && marker="${c_ok}${g_active}${c_off}"
    [ "$stale" = 1 ] && marker="${c_err}${g_stale}${c_off}"
    [ "$stale" = 2 ] && marker="${c_muted}${g_backoff}${c_off}"
  elif [ "$stale" = 1 ]; then
    marker="$(fade "$c_err")${g_stale}${c_off}"
  elif [ "$stale" = 2 ]; then
    marker="$(fade "$c_muted")${g_backoff}${c_off}"
  fi
  meter_bodies=(); meter_cds=(); meter_cd_colors=()
  add_meter 5h "$p5" "$r5"
  add_meter 7d "$p7" "$r7"
  if [ "${rej:-0}" -gt "$now" ]; then
    marker="${c_err}${g_active}${c_off}"
    [ "$is_active" = true ] || marker="$(fade "$c_err")${g_active}${c_off}"
  fi
  local strike=""
  if [ "${disabled:-0}" = 1 ]; then
    marker="${c_muted}${g_disabled}${c_off}"; strike="$c_strike"
  fi
  if [ -n "$email" ]; then
    # Padded outside the name's styling, so a strikethrough covers the name alone.
    printf '%s' "${marker} ${c_italic}${strike}${label}${email}${c_off}$(printf '%*s' $(( 6 - ${#email} )) '')  $(join_meters)"
  else
    printf '%s' "${marker} $(join_meters)"
  fi
}

usage_cache="$HOME/.claude-swap-backup/cache/usage.json"
if [ -f "$usage_cache" ]; then
  state_in="$cswap_state"
  [ -f "$state_in" ] || state_in=/dev/null
  # A `cswap run` session's CLAUDE_CONFIG_DIR is the profile <backup>/sessions/<num>-<email>,
  # so its account is that <num>, not the default login sequence.json names.
  session_acct=null
  case "${CLAUDE_CONFIG_DIR:-}" in
    "$HOME/.claude-swap-backup/sessions/"[0-9]*) b=${CLAUDE_CONFIG_DIR%/}; session_acct=${b##*/}; session_acct=${session_acct%%-*} ;;
  esac
  # The payload's rate_limits, which every API response refreshes, replace the
  # cache's meters on the one account they belong to. The payload names no
  # account, and the session's last response can predate a switch, so the owner
  # is the single account whose cached 7d window resets within 60 s of the
  # payload's; with no single match the cache stands.
  cswap_rows=$(jq -r -s --argjson session "$session_acct" --argjson now "$now" \
      --arg l5 "$live5" --arg l5r "$live5_reset" --arg l7 "$live7" --arg l7r "$live7_reset" '
    def num(v; d): if (v | type) == "number" then (v | floor)
                   elif (v | type) == "string" then (((v | tonumber?) // d) | floor)
                   else d end;
    def epoch(v): if (v | type) == "string" and (v | length) >= 19
                  then ((v[:19] + "Z") | fromdateiso8601? // 0) else 0 end;
    def near(a; b): (a - b) as $d | (if $d < 0 then -$d else $d end) <= 60;
    (.[1] // {}) as $state
    | ($session // $state.activeAccountNumber // 0) as $active
    # A cache row outlives its account, and a slot number is reused, so a row counts
    # only while sequence.json has the same email and organization in that slot.
    | def who: [.email, (.organizationUuid // "")];
      ((.[0].accounts // {}) | if $state.accounts then with_entries(select(
         .key as $k | $state.accounts[$k] as $reg | $reg != null and (.value | who) == ($reg | who)))
       else . end) as $acc
    | (num($l7r; 0)) as $live7_reset
    | (if $l5 == "" or $l7 == "" or $live7_reset == 0 then null
       else [ $acc | to_entries[]
              | select(near(epoch(.value.lastGood.seven_day.resets_at); $live7_reset)) | .key ]
            | if length == 1 then .[0] else null end end) as $owner
    | ($acc | keys | map(tonumber) | sort | map(tostring))[] as $k
    | ($acc[$k] // {}) as $a
    | ($a.lastGood // {}) as $lg
    | ($lg.five_hour // {}) as $fh
    | ($lg.seven_day // {}) as $sd
    | ($k == $owner) as $live
    | [ $k, (($a.email // "") | split("@")[0]),
        (if ($k | tonumber) == $active then "true" else "false" end),
        (if $live then $now else num($a.fetchedAt; 0) end | tostring),
        (if $live then num($l5; -1) else num($fh.pct; -1) end | tostring),
        (if $live then num($l5r; 0) else epoch($fh.resets_at) end | tostring),
        (if $live then num($l7; -1) else num($sd.pct; -1) end | tostring),
        (if $live then $live7_reset else epoch($sd.resets_at) end | tostring),
        (num($a.backoffUntil; 0) | tostring),
        (epoch($lg.rejected.resets_at // "") | tostring),
        (if $state.accounts[$k].disabled == true then "1" else "0" end) ]
    | join("\u001f")' "$usage_cache" "$state_in" 2>/dev/null)

  # stale: 0 fresh, 1 old cache, 2 old cache because cswap is waiting out a 429
  # (no kick: cswap would skip the fetch until backoffUntil anyway).
  # \x1f, not tab: read merges runs of a whitespace IFS, so an empty field (no email) shifts the rest left.
  while IFS=$'\x1f' read -r num email is_active fetched p5 r5 p7 r7 backoff rej disabled; do
    [ -z "$num" ] && continue
    stale=$(( now - fetched > 900 ))
    [ "$stale" = 1 ] && [ "${backoff:-0}" -gt "$now" ] && stale=2
    [ "$stale" = 1 ] && any_stale=1
    account_lines+=("$(render_row "$email" "$stale")")
  done <<< "$cswap_rows"
fi
if [ ${#account_lines[@]} -eq 0 ]; then
  if [ -n "$live5" ] || [ -n "$live7" ]; then
    is_active=true p5=${live5:--1} r5=$live5_reset p7=${live7:--1} r7=$live7_reset
    account_lines+=("$(render_row "" 0)")
  elif [ -f "$cswap_state" ]; then
    account_lines+=("${c_off}  ${c_muted}cswap: stale${c_off}")
    any_stale=1
  fi
fi

cswap_bin="$HOME/.local/bin/cswap"
kick_stamp="$HOME/.claude-swap-backup/cache/.statusline-kick"
if [ "$any_stale" = 1 ] && [ -x "$cswap_bin" ]; then
  last_kick=0
  [ -f "$kick_stamp" ] && last_kick=$(cat "$kick_stamp" 2>/dev/null || echo 0)
  if [ $(( now - last_kick )) -ge 120 ]; then
    printf '%s\n' "$now" > "$kick_stamp"
    ( "$cswap_bin" auto --once --dry-run >/dev/null 2>&1 & )
  fi
fi

# ── assemble ─────────────────────────────────────────────────
out="$claude_section"
for line in "${account_lines[@]}"; do
  out="${out}\n${line}"
done
printf '%b' "$out"
exit 0
