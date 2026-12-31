# Raritio

Raritio je osobná Android aplikácia na správu zbierky Pokémon a MTG kariet. Umožňuje skenovanie kariet, sledovanie cien, vlastné balíky, vlastné fotky kariet a zdieľanie balíkov s kamošmi.

- GitHub: https://github.com/zdenoiva/raritio
- Releases: https://github.com/zdenoiva/raritio/releases
- Web/QR stránka: https://zdenoiva.github.io/raritio/

## Aktuálna verzia

- **1.2.3**
- Android package: `sk.zdenoiva.raritio`

## Funkcie

- Pokémon a MTG karty, ceny z Cardmarket / TCGdex / Scryfall
- MTG deck builder: Casual 60 a Commander 100 z vlastnej zbierky, virtuálne základné landy a sideboard
- Skenovanie kariet kamerou bez spúšte (živý náhľad + OCR) a vizuálne rozpoznávanie
- Prevedenia kariet oddelene (Normal / Holo / Reverse / Poké Ball / Master Ball / Etched, MTG Normal / Foil / Etched) a počty kusov (×2, ×3…)
- Vlastné balíky, moderné radenie, presúvanie kariet
- Zdieľané balíky priamo vo výbere balíkov
- Celoobrazovkový skener s orezom karty pre lepšie OCR
- PINom šifrované zálohy do `Downloads/Raritio`, maximálne 5 súborov; na novom telefóne obnovia všetko vrátane účtu, Ximilar tokenu a ochrany aplikácie
- Voliteľná ochrana aplikácie 6-miestnym PINom pri spustení a po návrate z pozadia (predvolene vypnutá)
- PIN v sprievodcovi pri prvom spustení; bez PINu sa automatické zálohy nespustia
- Vlastné fotky kariet s badge **Custom**
- Zdieľané balíky cez Supabase (read-only pre kamošov)
- Zdieľanie konkrétnym kamošom bez skenovania
- Likes kariet v zdieľaných balíkoch (jeden like na kamoša)
- Skenovanie nových kariet vrátane Tera ex a reverse holo (číslo + set kód, vizuálne rozpoznávanie DINOv2)
- Vyhľadávanie hráčov, odporúčania z krajiny a friend requesty
- Záujem o karty („Mám záujem“) s krátkou konverzáciou a upozorneniami v appke
- Zvonec upozornení sa pri neprečítaných oznamoch rozsvieti, ukáže číslo a pri novom ozname krátko zacinkne; po návrate do appky sa upozornenia skontrolujú hneď
- Prvotný sprievodca nastavením s predvolenou Glass témou
- QR kódy a Android share menu
- AI pre-grading kariet cez Ximilar (predná + zadná strana)
- Kontrola aktualizácií z GitHub Releases
- Lokálna cache obrázkov kariet (limit 500 MB, LRU) a vlastné fotky kariet v internom úložišti; obrázky sa načítavajú cez lokálny server na `127.0.0.1` a fungujú aj offline
- Hudba v pozadí pre každú tému (Classic, Pokémon, Magic, Stone, Glass) s prepínačom a hlasitosťou v Nastaveniach → Hudba; pauza na pozadí a pri zamknutí appky
- Jazyky: slovenčina, angličtina, nemčina a čeština (auto podľa telefónu, zmena v Nastaveniach → Jazyk); web má všetky štyri jazykové verzie

## Skenovanie kariet

1. Skener beží automaticky: farebné snímky kamery sa spracúvajú v izoláte, karta sa nájde podľa farebných hrán okolo rámika a perspektívne sa vyrovná (homografia) na obdĺžnik 2,5 : 3,5 bez stola.
2. ML Kit číta iba zväčšený pás s názvom (podľa najväčšieho písma, bez viet pravidiel ako Tera) a zväčšený spodok karty. Po stabilnom čítaní appka sama spraví kvalitnú snímku s autofocusom (ako spúšť) a kartu vyhľadá.
3. Spodná lišta dá číslo `030/131` a kód setu `PRE`; hľadanie používa presnú zhodu `localId` a set (žiadne zámeny 030 vs 130). Ak sa kód setu prečíta chybne, skúsi to bez neho.
4. Spúšť je poistka na ručné odfotenie (a na galériu); obrazovka skenera je zamknutá na výšku.
5. Záložné **vizuálne rozpoznávanie**: DINOv2-small (ONNX) + index všetkých ~22 000 anglických kariet TCGdexu. Model a index (~33 MB) sa stiahnu raz na pozadí a počítajú v izoláte; pri silnom OCR sa vizuál nespúšťa. Index sa dá prestavať cez `tool/build_visual_index.py`.
6. Rovnaká karta s rovnakým prevedením sa pridaním počíta ako ďalší kus (×2, ×3…). Prevedenia (Normal, Holo, Reverse Holo, Poké Ball / Master Ball reverse, Etched, MTG Normal / Foil / Etched) sú oddelené položky.

## AI grading

Ohodnotenie kariet používa **Ximilar Card Grader**. Free plán Ximilaru má 1 000 kreditov mesačne a jedno hodnotenie prednej + zadnej strany stojí 100 kreditov, teda **10 hodnotení zdarma**.

Token sa vkladá iba priamo v appke: **Nastavenia → AI ohodnotenie kariet**. Ukladá sa v Android Keystore-backed secure storage a je súčasťou PINom chránenej zálohy, takže sa pri obnove na novom zariadení prenesie spolu s ostatnými dátami. Do APK sa nikdy nevkladá cez build.

Výsledok je AI odhad (PSA-style), nie oficiálna známka PSA/BGS/CGC.

## Zdieľanie balíkov

Zdieľanie používa **Supabase** (Auth, Postgres, RLS). Pred použitím je potrebné v Supabase:

1. Zapnúť **Authentication → Providers → Anonymous sign-ins**.
2. Spustiť SQL z [`supabase/schema.sql`](supabase/schema.sql) v SQL Editore.
3. Do GitHub Actions secrets pridať `SUPABASE_URL` a `SUPABASE_ANON_KEY`.

V appke: **Spravovať balík → Zdieľať balík**. Kamoš naskenuje QR alebo zadá kód v **Zdieľané**.

Raritio používa anonymný Supabase účet. PINom chránená záloha obsahuje aj prihlasovaciu session, takže po obnove na novom zariadení sa obnoví prístup k zdieľaným balíkom. Ak session medzičasom vyprší, vytvorí sa nový účet.

## Zálohy, PIN a ochrana aplikácie

- PIN má 6 číslic a nastavuje sa v sprievodcovi pri prvom spustení alebo v **Nastaveniach → PIN a ochrana aplikácie**. Dá sa preskočiť, ale bez PINu sa automatické zálohy nespustia a manuálna záloha sa nedá vytvoriť.
- Záloha je šifrovaná AES-256-GCM kľúčom odvodeným z PINu (PBKDF2-SHA256). Obsahuje balíky, karty a vlastné fotky, decky, históriu, nastavenia, Supabase účet, Ximilar token a voľbu ochrany aplikácie. PIN sa nikde neukladá.
- Obnova na novom zariadení: **Sprievodca → Mám zálohu**, vybrať súbor a zadať PIN. Obnoví sa všetko vrátane účtu, Ximilar tokenu a ochrany aplikácie; PIN sa zároveň nastaví pre ďalšie zálohy.
- Prezývka, kamarátsky kód, kamoši a zdieľané balíky patria k anonymnému účtu (Supabase), nie k lokálnym dátam. Záloha nesie prihlásenie k účtu: na novom telefóne bez vlastného pomenovaného profilu sa účet zo zálohy prevezme automaticky (starý telefón sa po rotácii session odhlási a vytvorí si nový účet — anonymný účet môže byť aktívny len na jednom telefóne). Ak má telefón už iný pomenovaný účet, appka pred obnovou ponúkne ponechať účet telefónu (obnovia sa len lokálne dáta) alebo prevziať účet zo zálohy. Rovnaký účet sa pri obnove vlastnej zálohy znovu neprihlasuje.
- Staré zálohy (`app`, `device`, heslo) sa dajú iba obnoviť; nové zálohy sa vytvárajú vždy s PINom.
- Po zmene PINu nové zálohy používajú nový PIN. Staršie zálohy vytvorené pred zmenou si vyžiadajú pôvodný PIN.
- Ochrana aplikácie je predvolene vypnutá. Po zapnutí sa PIN vyžaduje pri studenom štarte a po návrate z pozadia po viac ako 60 sekundách. PIN sa nedá obnoviť; pri zabudnutí pomôže iba vymazanie dát appky.

## Jazyky

- Aplikácia a web hovoria po slovensky, anglicky, nemecky a česky. Pri prvom spustení sa jazyk vyberie podľa jazyka telefónu; nepodporovaný jazyk použije angličtinu. Zmena: **Nastavenia → Jazyk**.
- Preklady appky sú v `assets/i18n/{en,de,cs}.json` (kľúč = slovenský text, hodnota reťazec alebo plurálový objekt `{one, few, other}`). Flutter ich používa cez `lib/l10n/app_language.dart` (`tr()`, `appLanguage`) a `lib/l10n/localized_material.dart` (náhrada `Text`, ktorá prekladá pri build-e). WebView dostáva vygenerovaný `assets/web_assets/i18n_catalog.js`; `assets/web_assets/i18n.js` prekladá DOM vrátane atribútov a sleduje nové uzly (MutationObserver).
- Postup pri úprave textov: `python tool/i18n_extract.py` (nájde nové reťazce), preklady do `tool/i18n_out/`, ručné doplnky do `tool/i18n_overrides.json`, potom `python tool/i18n_build.py`. Web stránky: `python tool/site_i18n_extract.py`, preklady do `tool/site_i18n_out/`, `python tool/site_i18n_build.py` (vytvorí `docs/en|de|cs/index.html`).

## Obrázky kariet a cache

- Obrázky kariet z CDN (Pokémon TCG, TCGdex, TCGPlayer, Scryfall) sťahuje appka cez vlastný lokálny HTTP server na `127.0.0.1` (náhodný port, tajný token v ceste). Server prijíma iba HTTPS URL z whitelistu domén, overuje `Content-Type: image/*` a veľkosť do 16 MB.
- Stiahnuté obrázky sa ukladajú do `image_cache` v internom úložišti appky. Limit je **500 MB**; najdlhšie nepoužité súbory sa pri prekročení automaticky mažú (LRU). WebView odpovede nedostáva do vlastnej cache (`no-store`), takže správcom cache je appka a „Vyčistiť stiahnuté obrázky“ v Nastaveniach → Obrázky kariet naozaj všetko zmaže.
- Vlastné fotky kariet (tlačidlo „Odfotiť vlastnú kartu“ pri kartách bez obrázka z internetu) sa ukladajú do `card_photos`; sú to používateľské dáta, takže ich LRU nemazá a do 500 MB limitu sa nepočítajú. Sú súčasťou PINom chránenej zálohy (pole `photos` v obálke, `{id: base64}`) a pri obnove na novom telefóne sa obnovia. Do zdieľaných ani posielaných balíkov sa vlastné fotky nedávajú.
- Staré vlastné fotky uložené ako data URI v stave appky sa pri prvom spustení automaticky presunú do `card_photos` a stav sa zmenší.
- Android manifest má `usesCleartextTraffic="false"`; HTTP je povolené iba pre `127.0.0.1` / `localhost` v `res/xml/network_security_config.xml`. CSP stránky povoľuje obrázky z `http://127.0.0.1:*`. Pri chybe lokálneho servera stránka skúsi pôvodnú HTTPS URL a až potom placeholder.

## Aktualizácie

Appka pri štarte maximálne raz za 24 hodín skontroluje [`latest.json`](latest.json) a ponúkne novšiu verziu. APK sa stiahne z GitHub Releases, overí sa SHA256 a otvorí sa systémový Android installer.

## Súkromie a disclaimer

Raritio je neoficiálna fanúšikovská aplikácia. Nie je spojená s Nintendo, The Pokémon Company, Creatures, GAME FREAK ani s Wizards of the Coast. Názvy a obrázky kariet patria ich vlastníkom. Aplikácia je bezplatná a bez reklám.

Zbierka a nastavenia sú v zariadení a v PINom chránených zálohách. Zdieľané balíky, profil a upozornenia sa ukladajú v Supabase. Fotky kariet pri AI hodnotení sa posielajú do Ximilaru; výsledok je iba odhad, nie oficiálna známka.

## Build

```bash
flutter pub get
flutter build apk --release
```

Release podpis vyžaduje `android/key.properties` a keystore mimo repozitára. Súbory `*.jks`, `key.properties` a lokálne APK sú v `.gitignore`.

## Release proces

1. Zvýšiť verziu v `pubspec.yaml` a `lib/app_version.dart`.
2. Doplniť `CHANGELOG.md` a vygenerovať `assets/web_assets/changelog.js` (`python tool/generate_changelog_js.py`). `latest.json` aktualizuje CI.
3. Commitnúť a pushnúť.
4. Vytvoriť tag `v<verzia>` a pushnúť ho.
5. GitHub Actions postaví APK, podpíše ho, vytvorí Release a aktualizuje `latest.json`.

## Changelog

Pozri [`CHANGELOG.md`](CHANGELOG.md).
