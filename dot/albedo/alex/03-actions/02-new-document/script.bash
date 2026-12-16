# Create an empty LibreOffice document and open it.
#
#   new-document [DIRECTORY]    (default: the current directory)
#
# The file starts with 0 bytes: LibreOffice opens it as a new document of the
# type its extension names and writes that format on the first save.

# Choose the directory
DIRECTORY=$(realpath -- "${1:-.}")

if [ ! -d "$DIRECTORY" ] || [ ! -w "$DIRECTORY" ]; then
	notify-send --app-name "" --expire-time=5000 "Cannot create a document in $DIRECTORY."
	exit 1
fi

# Select the format
FORMAT=$(
	printf '%s\n' \
		"Text (odt)" \
		"Text (docx)" \
		"Spreadsheet (ods)" \
		"Spreadsheet (xlsx)" \
		"Presentation (odp)" \
		"Presentation (pptx)" \
		"Drawing (odg)" |
		tofi --prompt-text "Format:" --require-match=true
)
[ -z "$FORMAT" ] && exit

EXTENSION=${FORMAT##*(}
EXTENSION=${EXTENSION%)}

# Select the name
NAME=$(
	printf '%s\n' "Untitled" |
		tofi --prompt-text "Name:" --require-match=false
)
NAME=${NAME//\//-}         # no subdirectories
NAME=${NAME%."$EXTENSION"} # no doubled extension
[ -z "$NAME" ] && exit

# Never overwrite an existing file
BASENAME="$NAME"
COUNT=1
while [ -e "$DIRECTORY/$BASENAME.$EXTENSION" ]; do
	BASENAME="$NAME-$COUNT"
	COUNT=$((COUNT + 1))
done
TARGET="$DIRECTORY/$BASENAME.$EXTENSION"

# Create the empty document and open it
: >"$TARGET"
exec soffice "$TARGET"
