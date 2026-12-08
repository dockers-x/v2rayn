#!/bin/bash
# Query the WebAPI health endpoint without curl/wget, which the runtime image
# does not ship. ASPNETCORE_URLS may list several addresses, so try each.
set -u

status=1
IFS=';' read -ra urls <<< "${ASPNETCORE_URLS:-http://0.0.0.0:5080}"

for url in "${urls[@]}"; do
    host_port="${url#*://}"
    host_port="${host_port%%/*}"
    host="${host_port%%:*}"
    port="${host_port##*:}"
    case "${host}" in
        0.0.0.0 | "[::]" | "*" | "+" | "") host=127.0.0.1 ;;
    esac
    port="${port:-80}"

    if exec 3<>"/dev/tcp/${host}/${port}"; then
        if printf 'GET /api/health HTTP/1.0\r\nHost: %s\r\n\r\n' "${host}" >&3 &&
            grep -q '"ok"' <&3; then
            status=0
            exec 3<&-
            break
        fi
        exec 3<&-
    fi
done

exit "${status}"
