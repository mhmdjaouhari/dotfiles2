#!/usr/bin/env bash
# Toggle wf-recorder. Usage: record.sh region|screen
# If already recording, stop. Otherwise ask for an audio source, then record.

if pkill -INT -x wf-recorder; then
    notify-send 'Recording saved' 'Saved to ~/Videos'
    exit 0
fi

mode="${1:-screen}"
sink=$(pactl get-default-sink)
source=$(pactl get-default-source)

# Build the menu: friendly labels + matching wf-recorder audio args
labels=("Desktop + Microphone" "Desktop audio (default output)" "Microphone (default input)" "No audio")
args=("MIX" "--audio=$sink.monitor" "--audio=$source" "")
while IFS=$'\t' read -r name desc; do
    [[ -z "$name" || "$name" == rec_mix* ]] && continue
    if [[ "$name" == *.monitor ]]; then labels+=("Output: ${desc#Monitor of }"); else labels+=("Input: $desc"); fi
    args+=("--audio=$name")
done < <(pactl -f json list sources 2>/dev/null | jq -r '.[] | [.name, .description] | @tsv')

idx=$(printf '%s\n' "${labels[@]}" | vicinae dmenu -f index -n 'Screen recording' -p 'Audio source…' --no-quick-look)
[[ -z "$idx" || ! "$idx" =~ ^[0-9]+$ ]] && exit 0   # cancelled
audio="${args[$idx]}"

geom=()
if [[ "$mode" == region ]]; then
    g=$(slurp) || exit 0
    geom=(-g "$g")
fi

# Desktop + mic: a temporary virtual sink that both get looped into.
# Nothing in it is played back, so there is no echo. Removed when recording ends.
modules=()
cleanup() {
    for m in "${modules[@]}"; do pactl unload-module "$m" 2>/dev/null; done
    pactl set-default-sink "$sink" 2>/dev/null
    pactl set-default-source "$source" 2>/dev/null
}
if [[ "$audio" == MIX ]]; then
    trap cleanup EXIT
    modules+=("$(pactl load-module module-null-sink sink_name=rec_mix sink_properties=device.description=Recording-Mix)")
    modules+=("$(pactl load-module module-loopback source="$sink.monitor" sink=rec_mix latency_msec=20)")
    modules+=("$(pactl load-module module-loopback source="$source" sink=rec_mix latency_msec=20)")
    # Keep the user's devices as default (a new sink can grab default)
    pactl set-default-sink "$sink"
    pactl set-default-source "$source"
    audio="--audio=rec_mix.monitor"
fi

file=~/Videos/rec-$(date +%F_%H-%M-%S).mp4
notify-send 'Recording started' "${labels[$idx]}"
wf-recorder ${audio:+"$audio"} "${geom[@]}" -f "$file"
