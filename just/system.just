# Local failed systemd units
[group('system')]
health:
    systemctl --failed
    systemctl --user --failed

# auditd: status | search <key> | ack | rotate
[group('system')]
auditd cmd='status' key='':
    @austatus {{ if cmd == "status" { "" } else if cmd == "search" { key } else { cmd } }}

# Verify nix store integrity
[group('system')]
store-verify:
    sudo systemctl start nix-store-verify
    @cat /var/lib/audit-wall/alerts/store-verify 2>/dev/null || echo "store clean"

store_lib := jqlib + '''
  def trust: if .ultimate then "local" elif (.signatures // [] | length) > 0 then "signed" elif .ca then "ca" else "suspect" end;
  to_entries | map(.value + {path: .key, trust: (.value | trust)}) | map(select(.registrationTime > now - $n * 86400))
'''

# [all, closure] path-info → per-day trust counts
store_table := store_lib + '''
  | (input | with_entries(.value = true)) as $live
  | group_by(.registrationTime | strflocaltime("%F")) | .[]
  | (map(.trust) | group_by(.) | map({(.[0]): length}) | add) as $c
  | [(.[0].registrationTime | strflocaltime("%F")), (map(.registrationTime) | max | age), length,
     (map(select($live[.path])) | length), $c.local // 0, $c.signed // 0, $c.ca // 0, $c.suspect // 0] | join("|")
'''

# Store registrations per day by trust, suspect paths, content verify
[group('system')]
store-audit host='' days='30':
    #!/usr/bin/env sh
    set -e
    h={{ host }}
    r() { if [ -n "$h" ]; then ssh {{ user }}@$h.{{ mgmt }} "$1"; else sh -c "$1"; fi; }
    j=$(r 'nix path-info --json-format 1 --all --json && nix path-info --json-format 1 --json -r /run/current-system')
    echo
    printf '%s' "$j" | jq -r --argjson n {{ days }} '{{ store_table }}' \
      | column -t -s '|' -N DAY,AGE,PATHS,LIVE,LOCAL,SIGNED,CA,SUSPECT -R AGE,PATHS,LIVE,LOCAL,SIGNED,CA,SUSPECT
    printf '%s' "$j" | jq -rn --argjson n {{ days }} 'input | {{ store_lib }} | .[] | select(.trust == "suspect") | "suspect: \(.path)"'
    r 'nix store verify --all --no-trust --quiet' && echo "contents verified"

# Install, update, and prune flatpaks
[group('system')]
update-flatpaks:
    sudo sh -c 'journalctl -f -o cat -u flatpak-repo --since "$(date "+%F %T")" & trap "kill $!" EXIT; systemctl start flatpak-repo'

# hardening-probe <preset> [--sweep] -- <cmd>
[group('system')]
probe +args:
    hardening-probe {{ args }}

# List NixOS generations
[group('system')]
generations:
    nixos-rebuild list-generations

# Collect garbage
[confirm("delete old generations + collect garbage?")]
[group('system')]
gc:
    nix-collect-garbage -d
