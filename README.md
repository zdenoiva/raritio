# Raritio

Raritio je osobná Android aplikácia na správu zbierky Pokémon a MTG kariet. Umožňuje skenovanie kariet, sledovanie cien, vlastné balíky, vlastné fotky kariet a zdieľanie balíkov s kamošmi.

- GitHub: https://github.com/zdenoiva/raritio
- Releases: https://github.com/zdenoiva/raritio/releases
- Web/QR stránka: https://zdenoiva.github.io/raritio/

## Aktuálna verzia

- **0.7.0** (beta)
- Android package: `sk.zdenoiva.raritio`

## Funkcie

- Pokémon a MTG karty, ceny z Cardmarket / TCGdex / Scryfall
- Skenovanie kariet kamerou a OCR
- Vlastné balíky, moderné radenie, presúvanie kariet
- Zdieľané balíky priamo vo výbere balíkov
- Celoobrazovkový skener s orezom karty pre lepšie OCR
- Bezheslové zálohy do `Downloads/Raritio`, šifrované app kľúčom, maximálne 5 súborov
- Vlastné fotky kariet s badge **Custom**
- Zdieľané balíky cez Supabase (read-only pre kamošov)
- Zdieľanie konkrétnym kamošom bez skenovania
- Likes kariet v zdieľaných balíkoch (jeden like na kamoša)
- Skenovanie nových kariet vrátane Tera ex a reverse holo (číslo + set kód, vizuálne rozpoznávanie DINOv2)
- Vyhľadávanie hráčov, odporúčania z krajiny a friend requesty
- Záujem o karty („Mám záujem“) s krátkou konverzáciou a upozorneniami v appke
- Prvotný sprievodca nastavením s predvolenou Glass témou
- QR kódy a Android share menu
- AI pre-grading kariet cez Ximilar (predná + zadná strana)
- Kontrola aktualizácií z GitHub Releases

## Skenovanie kariet

1. Fotka sa oreže na stredových 95 % šírky (pomer karty 2,5 : 3,5) a zmenší na 1600 px.
2. ML Kit prečíta text; názov karty sa vyberá podľa najväčšieho písma v hornej časti (dlhé vety pravidiel ako Tera sa ignorujú).
3. Spodná lišta karty sa číta samostatne (zväčšená na 1600 px, odtiene sivej): číslo karty `030/131` a kód setu `PRE`.
4. Vyhľadáva sa na TCGdexe podľa názvu + čísla + setu (presná zhoda `localId`, bez číselných zámen 030 vs 130).
5. Keď OCR nemá číslo alebo názov, fotí sa ešte až 2× a vezme sa najlepší výsledok.
6. Záložné **vizuálne rozpoznávanie**: DINOv2-small (ONNX) + index všetkých ~22 000 anglických kariet TCGdexu. Model a index (~33 MB) sa stiahnu raz na pozadí; index sa dá prestavať cez `tool/build_visual_index.py`.

## AI grading

Ohodnotenie kariet používa **Ximilar Card Grader**. Free plán Ximilaru má 1 000 kreditov mesačne a jedno hodnotenie prednej + zadnej strany stojí 100 kreditov, teda **10 hodnotení zdarma**.

Token sa dá vložiť priamo v appke: **Nastavenia → AI ohodnotenie kariet**. Pre release build sa dá nastaviť aj GitHub Actions secret `XIMILAR_API_TOKEN` a workflow ho odovzdá cez `--dart-define`.

Výsledok je AI odhad (PSA-style), nie oficiálna známka PSA/BGS/CGC.

## Zdieľanie balíkov

Zdieľanie používa **Supabase** (Auth, Postgres, RLS). Pred použitím je potrebné v Supabase:

1. Zapnúť **Authentication → Providers → Anonymous sign-ins**.
2. Spustiť SQL z [`supabase/schema.sql`](supabase/schema.sql) v SQL Editore.
3. Do GitHub Actions secrets pridať `SUPABASE_URL` a `SUPABASE_ANON_KEY`.

V appke: **Spravovať balík → Zdieľať balík**. Kamoš naskenuje QR alebo zadá kód v **Zdieľané**.

> Beta používa anonymný Supabase účet viazaný na zariadenie. Pri preinštalovaní sa karty zo zálohy obnovia, ale prístup k zdieľaným balíkom sa môže stratiť. Neskôr môžeme doplniť emailové prihlásenie.

## Aktualizácie

Appka pri štarte maximálne raz za 24 hodín skontroluje [`latest.json`](latest.json) a ponúkne novšiu verziu. APK sa stiahne z GitHub Releases, overí sa SHA256 a otvorí sa systémový Android installer.

## Build

```bash
flutter pub get
flutter build apk --release
```

Release podpis vyžaduje `android/key.properties` a keystore mimo repozitára. Súbory `*.jks`, `key.properties` a lokálne APK sú v `.gitignore`.

## Release proces

1. Zvýšiť verziu v `pubspec.yaml` a `lib/app_version.dart`.
2. Doplniť `CHANGELOG.md` a `latest.json`.
3. Commitnúť a pushnúť.
4. Vytvoriť tag `v<verzia>` a pushnúť ho.
5. GitHub Actions postaví APK, podpíše ho, vytvorí Release a aktualizuje `latest.json`.

## Changelog

Pozri [`CHANGELOG.md`](CHANGELOG.md).
