#!/usr/bin/env bash
#
# Nach einem roten E2E-Lauf: Läuft noch jeder Dienst des lokalen Stacks, und was haben
# Edge Runtime, Kong und Auth gemeldet? Ohne das sieht man nur, dass die App eine
# Absage bekam, nicht warum. Aufruf ohne Argumente, aus dem Checkout.
#
# Das Repo ist öffentlich: Tokens und Schlüssel werden zu ***, auch wenn sie nur für den
# lokalen Stack gelten, und Adressen enden am Fragezeichen. Was Kong und Auth gelungen
# ist, fällt weg, sonst stünden dort Tausende Zeilen.

PROJEKT="$(sed -n 's/^project_id = "\(.*\)"$/\1/p' supabase/config.toml)"

echo "== Dienste =="
docker ps --all --quiet --filter "label=com.supabase.cli.project=$PROJEKT" |
  xargs --no-run-if-empty docker inspect --format '{{.Name}}: {{.State.Status}}, Exit-Code {{.State.ExitCode}}, automatische Neustarts: {{.RestartCount}}'

for DIENST in edge_runtime kong auth; do
  echo "== $DIENST =="
  docker logs --timestamps "supabase_${DIENST}_$PROJEKT" 2>&1 |
    grep -vP 'HTTP/[0-9.]+" [123]\d\d |^(?!.*"error").*"level":"info"|\[notice\]' |
    sed -E '
      s/eyJ[A-Za-z0-9._-]+/***/g
      s/sb_(publishable|secret)_[A-Za-z0-9_-]+/***/g
      s/\?[^" ]+/?***/g
      s/("[a-z_]*(token|password|secret|key)[a-z_]*": ?")[^"]+/\1***/gI' |
    tail -n 200
done
