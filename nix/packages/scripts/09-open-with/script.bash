# open-with: an "Open with…" menu for any file, shown in tofi.
#
#   open-with FILE...            pick an app; then "Just once" or "Always"
#   open-with --default FILE...  use the default app if you have set one,
#                                otherwise ask (once per file type)
#
# The app list comes from the MimeType= lines that installed apps declare in
# their .desktop files, so nothing has to be maintained by hand. "Always"
# writes the choice to ~/.config/mimeapps.list (via `gio mime`), which
# xdg-open, gio and every GTK/Qt app honour too.

set -euo pipefail

mode=pick
if [[ ${1-} == --default ]]; then
	mode=default
	shift
fi
[[ $# -gt 0 ]] || exit 0

notify() {
	if command -v notify-send >/dev/null; then
		notify-send -a open-with "$@"
	else
		printf 'open-with: %s\n' "$*" >&2
	fi
}

# ---------------------------------------------------------------- lookups ---

IFS=: read -ra data_dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
IFS=: read -ra config_dirs <<<"${XDG_CONFIG_HOME:-$HOME/.config}:${XDG_CONFIG_DIRS:-/etc/xdg}"

# Desktop-file ID -> path of the file that wins (first in XDG_DATA_DIRS order).
desktop_path() {
	local d
	for d in "${data_dirs[@]}"; do
		if [[ -f $d/applications/$1 ]]; then
			printf '%s\n' "$d/applications/$1"
			return 0
		fi
	done
	return 1
}

# Name= from the [Desktop Entry] group.
desktop_name() {
	awk -F= '
    /^\[/ { in_entry = ($0 == "[Desktop Entry]"); next }
    in_entry && $1 == "Name" { print substr($0, index($0, "=") + 1); exit }
  ' "$1"
}

# Default app you have set explicitly in a mimeapps.list (not glib's guess).
explicit_default() {
	local mime=$1 f id
	local -a lists=()
	for f in "${config_dirs[@]}"; do lists+=("$f/mimeapps.list"); done
	for f in "${data_dirs[@]}"; do lists+=("$f/applications/mimeapps.list"); done
	for f in "${lists[@]}"; do
		[[ -r $f ]] || continue
		while IFS= read -r id; do
			[[ -n $id ]] && desktop_path "$id" >/dev/null && {
				printf '%s\n' "$id"
				return 0
			}
		done < <(awk -v mime="$mime" '
      /^\[/ { in_defaults = ($0 == "[Default Applications]"); next }
      in_defaults && index($0, mime "=") == 1 {
        n = split(substr($0, length(mime) + 2), ids, ";")
        for (i = 1; i <= n; i++) print ids[i]
      }
    ' "$f")
	done
	return 1
}

# Every visible application: "ID<TAB>Name<TAB>MimeType", sorted by name.
scan_apps() {
	local d f id
	local -A seen=()
	local -a files=()
	for d in "${data_dirs[@]}"; do
		for f in "$d"/applications/*.desktop; do
			[[ -f $f ]] || continue
			id=${f##*/}
			[[ -n ${seen[$id]-} ]] && continue
			seen[$id]=1
			files+=("$f")
		done
	done
	((${#files[@]})) || return 0
	awk -F= '
    function emit() {
      if (file != "" && !hidden && type == "Application" && name != "") {
        id = file; sub(/.*\//, "", id); print id "\t" name "\t" mimes
      }
    }
    FNR == 1 { emit(); file = FILENAME; name = ""; type = ""; mimes = ""; hidden = 0; in_entry = 0 }
    /^\[/ { in_entry = ($0 == "[Desktop Entry]"); next }
    !in_entry { next }
    $1 == "Name" && name == "" { name = substr($0, index($0, "=") + 1) }
    $1 == "MimeType" { mimes = $2 }
    $1 == "Type" { type = $2 }
    ($1 == "NoDisplay" || $1 == "Hidden") && $2 == "true" { hidden = 1 }
    END { emit() }
  ' "${files[@]}" | sort -t $'\t' -k2,2f
}

app_table=
apps_table() { # scan once, reuse
	[[ -n $app_table ]] || app_table=$(scan_apps)
	printf '%s\n' "$app_table"
}

# Apps that declare they handle MIME, one ID per line. glib also counts
# parent types (a text editor for text/x-python) but reads mimeinfo.cache,
# which only exists where update-desktop-database ran (NixOS and Home Manager
# profiles: yes; ~/.local/share/applications: maybe not), so apps declaring
# the exact type are added from a direct scan as well.
apps_for() {
	LC_ALL=C gio mime "$1" 2>/dev/null | awk '
    /^Registered applications:/ { on = 1; next }
    /^[^ \t]/ { on = 0 }
    on { gsub(/^[ \t]+|[ \t]+$/, ""); if ($0 != "") print }
  ' || true
	apps_table | awk -F'\t' -v mime="$1" 'index(";" $3, ";" mime ";") { print $1 }'
}

menu() { # menu PROMPT < lines  -> chosen line (empty if cancelled)
	tofi --prompt-text="$1" --require-match=true || true
}

# ------------------------------------------------------------------ main ----

mime=$(LC_ALL=C gio info --attributes=standard::content-type -- "$1" 2>/dev/null |
	awk -F': ' '/standard::content-type/ { print $2; exit }' || true)
mime=${mime:-application/octet-stream}

launch() { # launch DESKTOP_ID FILE...
	local path
	path=$(desktop_path "$1") || {
		notify "Cannot find $1"
		exit 1
	}
	shift
	local err
	if ! err=$(gio launch "$path" "$@" 2>&1); then
		notify "Could not open with ${path##*/}" "$err"
		exit 1
	fi
}

if [[ $mode == default ]] && id=$(explicit_default "$mime"); then
	launch "$id" "$@"
fi

# Build the menu: apps for this type first (current default on top), then
# a way out to every installed app.
declare -A label_to_id=()
declare -a labels=()
add_app() { # add_app ID [NAME]
	local id=$1 name=${2-} path label
	if [[ -z $name ]]; then
		path=$(desktop_path "$id") || return 0
		name=$(desktop_name "$path")
		[[ -n $name ]] || name=${id%.desktop}
	fi
	label=$name
	[[ -n ${label_to_id[$label]-} && ${label_to_id[$label]} != "$id" ]] && label="$name (${id%.desktop})"
	[[ -n ${label_to_id[$label]-} ]] && return 0
	label_to_id[$label]=$id
	labels+=("$label")
}

app_table=$(scan_apps)
current=$(explicit_default "$mime" || true)
[[ -n $current ]] && add_app "$current"
while IFS= read -r id; do add_app "$id"; done < <(apps_for "$mime")

other="Other application…"
if ((${#labels[@]})); then
	choice=$(printf '%s\n' "${labels[@]}" "$other" | menu "Open with ($mime): ")
else
	choice=$other
fi
[[ -n $choice ]] || exit 0

if [[ $choice == "$other" ]]; then
	labels=()
	label_to_id=()
	while IFS=$'\t' read -r id name _; do add_app "$id" "$name"; done < <(apps_table)
	choice=$(printf '%s\n' "${labels[@]}" | menu "Open with (any app): ")
	[[ -n $choice ]] || exit 0
fi
id=${label_to_id[$choice]}

once="Just once"
always="Always use $choice for $mime"
if [[ $id == "$current" ]]; then
	answer=$once # already the default, nothing to remember
elif [[ $mode == default ]]; then
	answer=$(printf '%s\n' "$always" "$once" | menu "Remember? ")
else
	answer=$(printf '%s\n' "$once" "$always" | menu "Remember? ")
fi
[[ -n $answer ]] || exit 0

if [[ $answer == "$always" ]]; then
	gio mime "$mime" "$id" >/dev/null 2>&1 ||
		notify "Could not save the default for $mime" \
			"Is ~/.config/mimeapps.list read-only (Home Manager xdg.mimeApps)?"
fi

launch "$id" "$@"
