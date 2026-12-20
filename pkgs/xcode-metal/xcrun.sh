# Apple's xcrun still picks the host MobileAsset with DEVELOPER_DIR set.
# Handle macOS Metal calls, preserving Apple's parsing for other tools.
original=("$@")
find=false
while (( $# )); do
  case "$1" in
    -f|-find|--find) find=true ;;
    -sdk|--sdk)
      case "${2-}" in macosx|"$SDKROOT") shift ;; *) break ;; esac ;;
    -r|--run|-no-cache|--no-cache|-n) ;;
    metal|metallib)
      tool=$METAL
      if [[ $1 == metallib ]]; then tool=$METALLIB; fi
      shift
      if "$find"; then printf '%s\n' "$tool"; exit 0; fi
      exec "$tool" "$@" ;;
    *) break ;;
  esac
  shift
done
exec /usr/bin/xcrun "${original[@]}"
