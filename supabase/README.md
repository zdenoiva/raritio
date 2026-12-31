# Supabase setup pre Raritio

Projekt: **Raritio** (`tqcqxestnrucblwtwkck`)

## 1. Vytvorenie tabuliek

1. Otvor [SQL Editor](https://supabase.com/dashboard/project/tqcqxestnrucblwtwkck/sql/new).
2. Skopíruj celý obsah [`schema.sql`](schema.sql).
3. Vlož ho do editora a klikni **Run**.
4. Po úspechu by mali existovať tabuľky `profiles`, `friendships`, `shared_binders`, `shared_binder_access` a `keepalive`.

## 2. Anonymous sign-in

1. Otvor [Authentication → Providers](https://supabase.com/dashboard/project/tqcqxestnrucblwtwkck/auth/providers).
2. Zapni **Anonymous sign-ins**.
3. Ulož zmeny.

Raritio používa anonymný Supabase účet + prezývku a friend kód. Bez zapnutého anonymous sign-in sa Zdieľané neprihlási.

## 3. Keepalive

GitHub Actions workflow `supabase-keepalive.yml` pingne tabuľku `keepalive` v pondelok a štvrtok. Free projekt sa tak nezastaví po 7 dňoch nečinnosti.

Workflow potrebuje repository secrets:

- `SUPABASE_URL` = `https://tqcqxestnrucblwtwkck.supabase.co`
- `SUPABASE_ANON_KEY` = anon public key

Anon key je verejný, ale držíme ho v secrets, aby nebol v kóde.

## 4. Migracia 0.6.0 – hráči a friend requesty

Pre onboarding, vyhľadávanie hráčov, odporúčania a friend requesty spusti v SQL Editore:

```text
supabase/2026-12-13_player_discovery.sql
```

Migrácia pridá:

- `profiles.country_code`, `profiles.discoverable`, `profiles.last_active_at`
- `friend_requests` a `blocked_users`
- RPC pre vyhľadávanie, odporúčania, žiadosti a blokovanie

Existujúce profily ostanú predvolene skryté (`discoverable = false`), kým si ich používateľ nezapne.

## 5. Migracia 0.6.1 – záujem o karty a upozornenia

Pre záujem o karty, krátke správy a upozornenia v appke spusti v SQL Editore až **po migrácii 0.6.0** (potrebuje tabuľku `friend_requests`):

```text
supabase/2026-12-13_interest_notifications.sql
```

Migrácia pridá:

- `shared_card_interests` – kto má záujem o ktorú kartu a v akom stave,
- `shared_card_interest_messages` – krátke textové správy k záujmu,
- `notifications` – upozornenia na lajky, záujmy, správy a žiadosti o kamarátstvo,
- RPC pre odoslanie záujmu, odpoveď, správy a čítanie upozornení.

Migrácia zároveň **zviditeľní existujúcich hráčov**: všetkým profilom s
`discoverable = false` nastaví `true`, aby sa dali vyhľadať. Profilom bez
krajiny doplní `country_code = 'SK'` (Slovensko). Kto nechce byť viditeľný,
vypne si to v profile (Zdieľané → Upraviť profil). Tento blok je určený na
jedno spustenie.

Ak sa 0.6.1 niekedy spustila pred 0.6.0, trigger na upozornenia pri
`friend_requests` sa nevytvoril a žiadosť o kamarátstvo nepridala zvonceku žiadne
upozornenie. Opraví to idempotentný skript (dá sa spustiť kedykoľvek):

```text
supabase/2026-12-31_fix_friend_request_notifications.sql
```

## 6. Migrácia 0.9.4 – Poslať balík

Pre odosielanie kópie balíka kamošom (QR / kód / upozornenie v appke) spusti v SQL Editore:

```text
supabase/2026-12-27_binder_transfer.sql
```

Migrácia pridá tabuľku `binder_transfers`, RPC funkcie na vytvorenie, náhľad, prevzatie a odoslanie balíka kamošom a rozšíri `notifications` o typ `binder_transfer` a stĺpec `transfer_token`. Bez tejto migrácie sa „Poslať balík“ nepodarí (ostatné funkcie fungujú ďalej).

## 7. Migracia 0.4.6

Pre skryte statistiky a počítanie tém spusti v SQL Editore aj (rovnaký súbor aktualizuje aj stĺpec `profiles.theme`):

```text
supabase/2026-10-31_public_stats.sql
```

## 8. Migracia 0.3.16

Pred inštaláciou verzie 0.3.16 spusti v SQL Editore:

```text
supabase/2026-10-31_account_privacy.sql
```

Migrácia:

- odstráni z profilu stĺpec `email`,
- pridá `delete_my_account()`,
- skryje `share_token` pred bežnými používateľmi a sprístupní ho len ownerovi cez RPC,
- opraví odobratie kamoša tak, aby mu zrušilo aj prístup k zdieľaným balíkom,
- opraví hromadné nastavenie kamošov.

## 9. Overenie

V SQL Editore môžeš spustiť:

```sql
select id, last_ping from public.keepalive;
```

Alebo manuálne spustiť workflow **Supabase keepalive** v GitHub Actions.

## Free tier

Free projekt má 500 MB DB, 1 GB storage a po 7 dňoch úplnej nečinnosti sa pauzne. Keepalive ping ho udrží aktívny. Ak by sa napriek tomu pauznul, treba ho v Supabase manuálne resume.
