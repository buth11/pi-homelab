# ksiegajdg

KsięgaJDG (rozliczenia JDG) w trybie serwerowym, dostęp tylko przez Tailscale (`https://ksiega.<tailnet>.ts.net`).
Obraz budowany lokalnie i importowany do containerd na g3-worker3 (`scripts/wdroz.sh` w repozytorium aplikacji),
stąd `imagePullPolicy: Never`. Dane: wyłącznie zaszyfrowany sejf na PVC; odszyfrowane tylko w emptyDir w pamięci.

Poza repo (tworzone ręcznie na klastrze):
- ConfigMap `ksiegajdg-ustawienia` z `KSIEGA_ORIGIN=https://ksiega.<tailnet>.ts.net`,
- plik `/dane/sejf.enc` wgrywany `kubectl cp`.

Uwagi:
- `local-path` ma reclaimPolicy Delete: usunięcie PVC albo namespace usuwa sejf. Najpierw kopia (`kubectl cp`).
- Ingress używa `tailscale.com/tags: tag:k8s-operator`, bo ACL tailnetu odrzuca domyślny `tag:k8s` (400 z operatora).
- To pierwsza NetworkPolicy w klastrze: wejście tylko z namespace `tailscale`, wyjście DNS + 443/993 do adresów publicznych.
  Sprawdzone 2026-12-06: sondy kubeleta działają, LAN (np. 192.168.50.10:6443) jest odrzucany.

Kopie: CronJob `ksiegajdg-kopia` (2:15) kopiuje zaszyfrowany `/dane/sejf.enc` na PVC `ksiegajdg-kopie` (smb-tank-fast,
snapshoty ZFS), 30 dni + najnowsza z miesiąca przez 24 miesiące; pod kopii ma NetworkPolicy blokującą cały ruch.
Alerty: `kopia-alerts.yaml`. Kopia ręczna: `kubectl -n ksiegajdg create job --from=cronjob/ksiegajdg-kopia kopia-reczna`.

Pełna instrukcja (pierwsze uruchomienie, aktualizacja, kopie, odzyskiwanie): `docs/wdrozenie.md` w repozytorium KsięgaJDG.
