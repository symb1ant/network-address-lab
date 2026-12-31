#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Fails if a file git tracks, or an untracked file it does not ignore, contains a MAC address or a
# private IPv4 address (10/8, 172.16/12, 192.168/16, 169.254/16, 100.64/10) that is not listed in
# Tools/allowed-addresses.txt. Real network data must never be committed.
#   Tools/check-addresses.sh
set -uo pipefail
cd "${0:A:h}/.."
allow_file="Tools/allowed-addresses.txt"

typeset -A allowed
allowed_prefixes=()
while IFS= read -r entry || [[ -n $entry ]]; do
    entry="${${entry%%\#*}//[[:space:]]/}"
    [[ -z $entry ]] && continue
    entry="${entry:l}"
    if [[ $entry == *'*' ]]; then allowed_prefixes+=("${entry%\*}"); else allowed[$entry]=1; fi
done < "$allow_file"

is_allowed() { # normalised address
    [[ -n ${allowed[$1]-} ]] && return 0
    typeset prefix
    for prefix in $allowed_prefixes; do [[ $1 == "$prefix"* ]] && return 0; done
    return 1
}

# Each match is a character that cannot be part of an address, then the address, then any address
# characters that follow it. The address check below rejects runs longer than an address, such as
# IPv6 addresses or long hex strings, so those are not reported.
search() { # extended regex
    git grep -I -n -o -i -E --untracked "$1" -- . ":(exclude)$allow_file"
}

failures=0
report() { # file, line, address
    echo "error: $1:$2: $3"
    (( failures++ ))
}

# Splits a git grep hit into file, line and token, dropping the leading boundary character and
# trailing punctuation.
split_hit() { # hit, boundary-pattern
    file="${1%%:*}"; local rest="${1#*:}"
    line="${rest%%:*}"; token="${rest#*:}"
    [[ $token == $~2* ]] && token="${token[2,-1]}"
    while [[ $token == *[.:-] ]]; do token="${token%?}"; done
}

typeset file line token mac group hex address
typeset -a o
# MAC addresses: 00:00:5e:00:53:01 or 00-00-5e-…, with or without leading zeros (macOS arp drops
# them), and Cisco's 0000.5e00.5301.
search '(^|[^0-9a-f:.-])([0-9a-f]{1,2}([:-][0-9a-f]{1,2}){5}|[0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4})[0-9a-f:.-]*' |
while IFS= read -r hit; do
    split_hit "$hit" '[^0-9A-Fa-f:.-]'
    token="${token:l}"
    mac=""
    if [[ $token =~ '^[0-9a-f]{1,2}([:-][0-9a-f]{1,2}){5}$' ]]; then
        for group in ${(s.:.)token//-/:}; do mac+="${(l:2::0:)group}:"; done
        mac="${mac%:}"
    elif [[ $token =~ '^[0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4}$' ]]; then
        hex="${token//./}"
        mac="${hex[1,2]}:${hex[3,4]}:${hex[5,6]}:${hex[7,8]}:${hex[9,10]}:${hex[11,12]}"
    else
        continue
    fi
    is_allowed "$mac" || report "$file" "$line" "$token"
done

# Private IPv4 addresses.
search '(^|[^0-9.])[0-9]{1,3}(\.[0-9]{1,3}){3}[0-9.]*' |
while IFS= read -r hit; do
    split_hit "$hit" '[^0-9.]'
    [[ $token =~ '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' ]] || continue
    o=(${(s:.:)token})
    (( o[1] <= 255 && o[2] <= 255 && o[3] <= 255 && o[4] <= 255 )) || continue
    address="$((o[1])).$((o[2])).$((o[3])).$((o[4]))"
    if (( o[1] == 10 || (o[1] == 172 && o[2] >= 16 && o[2] <= 31) || (o[1] == 192 && o[2] == 168) ||
          (o[1] == 169 && o[2] == 254) || (o[1] == 100 && o[2] >= 64 && o[2] <= 127) )); then
        is_allowed "$address" || report "$file" "$line" "$token"
    fi
done

if (( failures )); then
    echo "error: $failures address(es) above may be real network data. Use made-up devices and" \
        "documentation ranges such as 192.0.2.0/24, or add a made-up address to $allow_file."
    exit 1
fi
echo "No unlisted MAC or private IP addresses found."
