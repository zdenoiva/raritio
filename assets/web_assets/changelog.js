// Generated from CHANGELOG.md by tool/generate_changelog_js.py.
window.RARITIO_CHANGELOG = [
  {
    "version": "1.2.9",
    "date": "2027-01-01",
    "changes": [
      "✨ MTG foil efekt – foilové, etched a glossy verzie MTG kariet dostali rovnaký holografický lesk a náklon ako holo Pokémon karty.",
      "🃏 Prvé otvorenie Deckov na hranie – pri prvom vstupe sa zobrazí vysvetlenie, ako automatické decky fungujú.",
      "🎵 Hudba a zvuky v úvode – úvodné nastavenie už obsahuje prepínače Zvuky aplikácie a Hudba v pozadí a spomína automatické decky pre Pokémon aj MTG."
    ]
  },
  {
    "version": "1.2.8",
    "date": "2027-01-01",
    "changes": [
      "🔄 Spoľahlivé ceny z PriceChartingu – dáta sa už načítavajú cez dostupné zrkadlá (PokePrices s celou tabuľkou grade a BankTCG ako záloha), takže ceny sa zobrazia aj vtedy, keď je primárna čítačka PriceChartingu zablokovaná; funguje to vrátane špeciálnych prevedení a setov ako 151 či Pokémon GO."
    ]
  },
  {
    "version": "1.2.7",
    "date": "2027-01-01",
    "changes": [
      "🏷️ Presnejšie ceny špeciálnych prevedení – PriceCharting sa už hľadá podľa konkrétneho prevedenia (napríklad Drednaw [Cracked Ice] 39/185), takže špeciálne fólie dostanú cenu svojho produktu namiesto základnej karty.",
      "🔄 Automatické opakovanie po zlyhaní – nepodarené načítanie ceny z PriceChartingu už kartu nezablokuje natrvalo; aplikácia to po 10 minútach skúsi znova (popri tlačidle Skúsiť znova)."
    ]
  },
  {
    "version": "1.2.6",
    "date": "2027-01-01",
    "changes": [
      "🎧 Podcast popri aplikácii Raritio už neprestane hrať – hudba sa prehráva cez prúdový natívny AudioTrack bez žiadosti o audio fokus a WebView už pred štartom nespustí vlastné audio.",
      "🎚️ Popis nastavení už nie je klikateľný – režim výkonu a jazyk sa dajú otvoriť iba tlačidlom, kliknutie na popis nič nerobí.",
      "🧹 Popis zvukov bez vety o zvončeku – z nastavenia zmizla veta o stlmení zvončeka; zvonček naďalej rešpektuje vypnuté zvuky."
    ]
  },
  {
    "version": "1.2.5",
    "date": "2027-01-01",
    "changes": [
      "🎚️ Režim výkonu bez nechceného výberu – kliknutím na popis sa už neotvára systémový výber, nastavenie sa otvára iba tlačidlom.",
      "🎵 Hudba a zvuky pohromade – sekcia Hudba sa premenovala na Hudba a zvuky a prepínač Zvuky aplikácie sa presunul pod ňu.",
      "🔔 Zvuky vrátane zvončeka – vypnutie zvukov aplikácie stlmí aj zvonček pri novej správe.",
      "🎧 Hudba a zvuky popri iných aplikáciách – Raritio už neberie audio fokus, takže podcast alebo iná hudba hraje ďalej súčasne s ním.",
      "🔉 Predvolená hlasitosť hudby 20 % – znížená z 25 % na 20 %; pôvodná hodnota 25 % (aj staršia 35 %) sa po aktualizácii automaticky zníži na 20 %.",
      "🖼️ Karty sa načítajú už počas splash screenu – úvodná obrazovka počká na viditeľné obrázky kariet, takže po štarte sa už nezobrazujú prázdne miesta."
    ]
  },
  {
    "version": "1.2.4",
    "date": "2027-01-01",
    "changes": [
      "🔁 Plynulejší prechod pri opakovaní hudby – skladby sú zakódované s vyššou kvalitou, takže pri návrate z konca na začiatok už nie je počuť jemné prasknutie."
    ]
  },
  {
    "version": "1.2.3",
    "date": "2026-12-31",
    "changes": [
      "🪨 Opravené orezanie kariet v Stone téme – obrázky kariet už nemajú zvláštne orezané horné rohy a vykresľujú sa normálne ako v ostatných témach."
    ]
  },
  {
    "version": "1.2.2",
    "date": "2026-12-31",
    "changes": [
      "🎸 Realistickejšie skladby všetkých tém – Classic, Pokémon, Magic, Stone aj Glass sú nové verzie nahraté zo skutočných akustických nástrojov (gitara, klavír, harfa, organ, recorder, tympány, vodné sklá) namiesto syntetických zvukov.",
      "🔉 Nižšia predvolená hlasitosť hudby – predvolená hlasitosť klesla z 35 % na 25 %; pôvodná nezmenená hodnota 35 % sa pri aktualizácii automaticky zníži na 25 %.",
      "🎵 Hudba sa spustí hneď po otvorení – skladba sa rozohrá automaticky po štarte aplikácie, bez čakania na prvý dotyk alebo otvorenie Nastavení."
    ]
  },
  {
    "version": "1.2.1",
    "date": "2026-12-31",
    "changes": [
      "🔁 Plynulé opakovanie hudby – skladby sa prehrávajú cez Web Audio s presnou slučkou, takže medzi koncom a začiatkom už nie je počuť medzeru."
    ]
  },
  {
    "version": "1.2.0",
    "date": "2026-12-31",
    "changes": [
      "🎵 Hudba v pozadí podľa témy – Classic hrá Aurora Chamber, Pokémon Sunlit Route, Magic Arcane Conclave, Stone Ember Picker a Glass Prism Overture.",
      "🔊 Nastavenia hudby – v Nastaveniach pribudla sekcia Hudba s prepínačom a hlasitosťou, oddelene od zvukov aplikácie.",
      "⏸️ Pauza a pokračovanie – hudba sa zastaví na pozadí aj pri zamknutí appky a po návrate plynulo pokračuje.",
      "✨ Splash a hlavičky – RARITIO na splash screene je bez vlnového efektu a X na zatváranie balíkov je vyššie."
    ]
  },
  {
    "version": "1.1.3",
    "date": "2026-12-31",
    "changes": [
      "🎯 Ikona zatvorenia v kruhu je presne vystredená – všetky modály používajú rovnakú vycentrovanú SVG ikonu.",
      "🌐 Popis karty sa prekladá celý – v hornej časti sa už prekladajú aj „typ“, „evolvuje z“ a ďalšie údaje.",
      "🈯 Tlačidlo prekladu karty sa prispôsobí jazyku – v angličtine sa nezobrazuje, v nemčine ponúka preklad do nemčiny a v češtine do češtiny."
    ]
  },
  {
    "version": "1.1.2",
    "date": "2026-12-31",
    "changes": [
      "🗂️ Opravené nepreložené texty v prehľade decku – štatistiky (landy, hodnota), farby a „navrhnuté automatikou“ sa už prekladajú do všetkých jazykov.",
      "⚙️ Výber jazyka v Nastaveniach – sekcia sa volá „Jazyk aplikácie“, bez zbytočného popisu a bez chybného otvárania natívneho výberu.",
      "🔍 Kompletné prekontrolovanie prekladov – doplnené chýbajúce texty v Pokémon deckoch, pravidlách a tooltipoch."
    ]
  },
  {
    "version": "1.1.1",
    "date": "2026-12-31",
    "changes": [
      "🩹 Oprava prekladov – po prepnutí jazyka už nezmiznú názvy kariet, ceny, súčty ani ikonky; texty, ktoré sú rovnaké vo všetkých jazykoch, zostávajú viditeľné.",
      "🌍 Doplnené preklady – preložené sú aj dynamické obrazovky (Prehľad, akcie balíka, dialógy, export, upozornenia, pravidlá kariet a ďalšie), ktoré predtým zostávali po slovensky.",
      "🎛️ Výber jazyka – v Nastaveniach má rovnakú veľkosť a písmo ako ostatné tlačidlá."
    ]
  },
  {
    "version": "1.1.0",
    "date": "2026-12-31",
    "changes": [
      "🌍 Raritio po anglicky, nemecky a česky – preložená je celá appka: balíky, skener, detail karty, zdieľanie, upozornenia, nastavenia aj všetky hlášky.",
      "🗣️ Jazyk podľa telefónu – pri prvom spustení si appka vezme jazyk telefónu (slovenčina, angličtina, nemčina, čeština); nepodporovaný jazyk použije angličtinu. Kedykoľvek ho zmeníš v Nastaveniach → Jazyk.",
      "🌐 Web v štyroch jazykoch – stránka Raritia má slovenskú, anglickú, nemeckú a českú verziu s prepínačom jazyka."
    ]
  },
  {
    "version": "1.0.10",
    "date": "2026-12-31",
    "changes": [
      "🖼️ Obrázky kariet v telefóne – stiahnuté karty sa ukladajú do lokálnej cache s limitom 500 MB (najdlhšie nepoužité sa automaticky nahrádzajú), takže sa už znovu nesťahujú a zobrazia sa aj bez internetu.",
      "📷 Vlastné fotky kariet v cache – fotka karty bez obrázka z internetu sa uloží do telefónu, je súčasťou PINom chránenej zálohy a do limitu cache sa nepočíta.",
      "⚙️ Nastavenia → Obrázky kariet – ukazuje veľkosť stiahnutých obrázkov aj vlastných fotiek a umožňuje vyčistiť stiahnuté obrázky (fotky zostanú)."
    ]
  },
  {
    "version": "1.0.9",
    "date": "2026-12-31",
    "changes": [
      "✨ Hviezdičky na úvodnej obrazovke – na kartu s R pribudli dve žiarivé iskry ako v ikonke appky (zlatá a biela), ktoré jemne žiaria a blikajú.",
      "🃏 Karty sa stihnú načítať – úvodná obrazovka sa mierne predĺži (najmenej 0,9 s) a na načítanie viditeľných kariet počká až 4,8 s, takže sa po otvorení appky nezobrazujú postupne."
    ]
  },
  {
    "version": "1.0.8",
    "date": "2026-12-31",
    "changes": [
      "✏️ Jazyková úprava – žiadosti sa teraz volajú „Žiadosti o kamarátstvo“ a v obnove zálohy sa používa „kamarátsky kód“ namiesto nesprávneho výrazu."
    ]
  },
  {
    "version": "1.0.7",
    "date": "2026-12-31",
    "changes": [
      "🔔 Klik na oznam ťa zavedie priamo na miesto činu – žiadosť o kamarátstvo otvorí rovno zoznam žiadostí s tlačidlami Prijať / Odmietnuť, lajk balík, záujem či správa konverzáciu, prijatý balík jeho prevzatie a prijaté kamarátstvo zoznam kamošov.",
      "📥 Žiadosti o kamarátstvo navrchu – v záložke Hráči sú čakajúce žiadosti prvé, takže ich vidíš hneď po otvorení a nemusíš hľadať pod vyhľadávaním.",
      "👤 Obnova už neprepíše cudzí účet – ak je telefón prihlásený do iného pomenovaného účtu, appka sa pred obnovou spýta: ponechať účet telefónu, alebo prevziať účet zo zálohy (rovnaká prezývka, kamarátsky kód a kamoši). Na novom telefóne bez účtu sa účet zo zálohy prevezme automaticky a appka upozorní, že starý telefón sa odhlási."
    ]
  },
  {
    "version": "1.0.6",
    "date": "2026-12-31",
    "changes": [
      "🔔 Zvonček upozornení je vidieť aj počuť – keď máš neprečítané upozornenie (napr. žiadosť o kamarátstvo), zvonček sa rozsvieti a ukáže číslo. Pri novom ozname krátko zacinkne a jemne sa rozhojdá.",
      "⚡ Kontrola upozornení hneď po návrate – po otvorení appky alebo návrate z pozadia sa nové oznamy načítajú okamžite, nie až po ďalšej pravidelnej kontrole.",
      "🔧 Plný výkon znova zapne všetky efekty – prepnutie z Úsporného režimu späť na Plný výkon vráti Holo, žiaru aj herné efekty a prepínače v Nastaveniach sa s ním zhodujú.",
      "🗝️ Komfortnejšie zadávanie PINu – okno na vytvorenie PINu je nižšie, po zadaní 6 číslic samo preskočí na zopakovanie a pri otvorenej klávesnici sa tlačidlá neprekrývajú s poľami.",
      "🌐 Web a pomoc – upozornenia na PIN, AI grading a súkromie sú na stránke nad sekciou Inštalácia a problémy, veľkosť APK sa už v pomoci neuvádza napevno."
    ]
  },
  {
    "version": "1.0.5",
    "date": "2026-12-31",
    "changes": [
      "🌌 Úvodná obrazovka Glass Aurora – vrstvené priehľadné karty, gradientové R a jemný vlnový efekt na nápise RARITIO.",
      "🖤 Tmavý štart bez bieleho orámovania – natívny launch screen používa tmavé pozadie a rovnaký kartový znak ako úvodná obrazovka.",
      "🖼️ Prednačítanie kariet počas štartu – úvodná obrazovka využije čas na načítanie viditeľných kariet aktuálneho balíka, takže sa po otvorení appky nezobrazujú postupne."
    ]
  },
  {
    "version": "1.0.4",
    "date": "2026-12-31",
    "changes": [
      "🔍 Mazanie hľadania v balíku – v poli „Hľadať v balíku“ pribudlo malé × na okamžité zmazanie textu.",
      "🎨 Ozdobná hlavička pre každú tému – hlavička dostala statické grafické prvky: Classic geometrické rámiky, Poke energetickú iskru, Magic zlatú korunu, Stone legendárny drahokam a Glass kryštálové fazety."
    ]
  },
  {
    "version": "1.0.3",
    "date": "2026-12-31",
    "changes": [
      "🖼️ Náhľady balíkov sú prednačítané – karty v dlaždiciach balíkov sa načítajú ešte pred otvorením výberu, takže pri otvorení sa zobrazia všetky naraz bez postupného naskakovania.",
      "✨ Dekoratívny sweep efekt je späť – v náhľadoch balíkov sa jemné presvetlenie kariet znova plynulo animuje po dokončení vysunutia panelu."
    ]
  },
  {
    "version": "1.0.2",
    "date": "2026-12-31",
    "changes": [
      "✨ Holo efekt ako v prvých verziách – jemný biely a dúhový lesk bez výrazného bieleho pásu. Reverse Holo má jemnú štruktúru a MTG Foil rovnaký efekt.",
      "⚡ Balíky sa otvárajú okamžite – výber balíkov sa zobrazí hneď po kliknutí, náhľady kariet sa načítajú až po otvorení a veľká mriežka balíka sa vykreslí až po zatvorení výberu."
    ]
  },
  {
    "version": "1.0.1",
    "date": "2026-12-30",
    "changes": [
      "⚡ Rýchlejšie otváranie balíkov – veľké balíky sa načítajú okamžite po častiach, prvé karty vidíš hneď.",
      "🔄 Ceny na pozadí najviac raz za 3 dni – automatická aktualizácia sa spustí až v pokoji a iba ak je posledná aktualizácia staršia ako 3 dni. Tlačidlo „Aktualizovať ceny“ je v Nastaveniach → Ceny a história.",
      "✅ Potvrdenie pred pridaním celej kolekcie – „Pridať všetky Pokémon karty“ a „Pridať všetky MTG karty“ sa najprv spýtajú v téme appky.",
      "🎛️ Režim výkonu bez automatického prepínania – profil sa vyberie v sprievodcovi a neskôr ho zmeníš v Nastaveniach; tlačidlo má rovnaký vzhľad ako ostatné tlačidlá.",
      "✨ Holo efekt je späť – výraznejší efekt pre Holo, Reverse Holo s jemnou štruktúrou aj MTG Foil; ostatné efekty zostali rovnaké.",
      "🔍 Rýchle mazanie vyhľadávania – v poli vyhľadávania je malé × na zmazanie textu jedným ťuknutím."
    ]
  },
  {
    "version": "1.0.0",
    "date": "2026-12-30",
    "changes": [
      "🔐 PIN na zálohy – zálohy sú šifrované 6-miestnym PINom. Bez PINu sa automatické zálohy nespustia. PIN si môžeš nastaviť v sprievodcovi alebo neskôr v Nastaveniach.",
      "📦 Úplná obnova na novom telefóne – po zadaní správneho PINu sa obnovia balíky, karty, vlastné fotky, decky, nastavenia, účet, Ximilar token aj ochrana aplikácie. Obnovu zo zálohy nájdeš už na prvom kroku sprievodcu.",
      "🛡️ Ochrana aplikácie – voliteľný PIN pri spustení a po návrate do appky. Predvolene vypnutá.",
      "🔑 Ximilar token – už nie je súčasťou APK; ukladá sa iba v telefóne a v PINom chránenej zálohe.",
      "🧹 Menšie a čistejšie APK – optimalizovaný build, novší podpis a menej zbytočných povolení.",
      "✅ Spoľahlivejšie vydania – každé vydanie pred buildom prejde testami, vrátane testov tém a výkonových profilov.",
      "🔗 Iba bezpečné odkazy – externé odkazy sa otvárajú iba cez HTTPS.",
      "ℹ️ O aplikácii a súkromí – v Nastaveniach pribudlo vysvetlenie, že Raritio je neoficiálna fanúšikovská aplikácia a čo sa deje s dátami."
    ]
  },
  {
    "version": "0.9.31",
    "date": "2026-12-30",
    "changes": [
      "🎨 Zdieľanie a posielanie balíka v téme – natívne obrazovky „Zdieľať balík“ a „Poslať balík“ už používajú farbu zvolenej témy vrátane tlačidiel, QR kódu a zoznamu kamošov; zrušenie zdieľania má medený akcent.",
      "⚙️ Nastavenia: sekcia Výkon je posunutá nižšie, tesne nad Zálohu a obnovu."
    ]
  },
  {
    "version": "0.9.30",
    "date": "2026-12-30",
    "changes": [
      "🎨 Jednotné témy v oknách a tlačidlách – všetky okná, aktívne voľby, ikony a tlačidlá používajú farbu zvolenej témy. Mazanie má namiesto červenej medený akcent.",
      "⚡ Výkonové profily – appka rozpozná slabší telefón a prispôsobí efekty. V sprievodcovi pribudol krok Výkon a v Nastaveniach režim Auto / Plný / Vyvážený / Úsporný.",
      "⬆️ Tlačidlo Nahor je viac priehľadné.",
      "📜 História verzií je jednoduchšia a s emotikonmi – rovnako aj vydania na GitHube."
    ]
  },
  {
    "version": "0.9.29",
    "date": "2026-12-30",
    "changes": [
      "💰 Opravená cena Gengara z Legendary Collection – Holo verzia má správne približne 240 € namiesto 1 900 € (to je cena Reverse Holo).",
      "🛠️ Rovnaká oprava pre ďalšie staré Holo karty s Reverse Holo variantom.",
      "🎨 Jemnejší Holo a Reverse Holo efekt v detaile karty – už nevyzerá vyblednuto."
    ]
  },
  {
    "version": "0.9.28",
    "date": "2026-12-30",
    "changes": [
      "💰 Ceny pre kórejské karty a karty chýbajúce v katalógu – doplnené cez japonský katalóg a TCGplayer.",
      "⬆️ Tlačidlo Nahor pri skrolovaní v zozname kariet – vráti ťa na začiatok.",
      "⏳ Štart bez bliknutia prázdneho balíka – najprv sa zobrazí „Načítavam karty…“, potom rovno tvoje karty."
    ]
  },
  {
    "version": "0.9.27",
    "date": "2026-12-30",
    "changes": [
      "💰 Cenový filter pri presune a kopírovaní kariet – pri „menej alebo rovnako“ sa zahrnú aj karty bez ceny.",
      "⚡ Plynulejšia aktualizácia cien – zoznam balíkov už nebliká a 800 kariet sa aktualizuje približne dvakrát rýchlejšie.",
      "📄 Export balíka do CSV a PDF – karty v rovnakom poradí ako v aplikácii, s cenami a obrázkami."
    ]
  },
  {
    "version": "0.9.26",
    "date": "2026-12-30",
    "changes": [
      "💰 Oprava zadávania ceny s čiarkou – filter prijíma 0,11 aj 0.11.",
      "✅ Bezpečnejšie prázdne alebo neplatné sumy – namiesto všetkých kariet appka vyzve na zadanie sumy."
    ]
  },
  {
    "version": "0.9.25",
    "date": "2026-12-30",
    "changes": [
      "💰 Cenový filter je inkluzívny – „viac alebo rovnako“ zahrnie aj presnú sumu, napríklad 1 €."
    ]
  },
  {
    "version": "0.9.24",
    "date": "2026-12-30",
    "changes": [
      "💰 Nový filter Cena karty v okne Presunúť alebo skopírovať karty."
    ]
  },
  {
    "version": "0.9.23",
    "date": "2026-12-30",
    "changes": [
      "✨ Správne obrázky pre McDonald's karty (napr. Tepig 13/25)",
      "📷 Výkon skenera"
    ]
  },
  {
    "version": "0.9.22",
    "date": "2026-12-30",
    "changes": [
      "📷 Automatické orezanie vlastnej fotky karty",
      "📷 Rovnaké správanie pre fotku z galérie",
      "⚡ Výkon"
    ]
  },
  {
    "version": "0.9.21",
    "date": "2026-12-30",
    "changes": [
      "🛠️ Oprava kórejskej karty (땅을기는날개 SV6a 026/064)",
      "✨ Spoľahlivejšie kórejské vyhľadávanie",
      "✨ Záložná cesta cez japonský katalóg"
    ]
  },
  {
    "version": "0.9.20",
    "date": "2026-12-30",
    "changes": [
      "✨ Oprava rozloženia nastavení",
      "⚡ Plynulejšie skrolovanie pri veľa kartách",
      "🛠️ Oprava skákania karty v detaile"
    ]
  },
  {
    "version": "0.9.19",
    "date": "2026-12-29",
    "changes": [
      "🎨 Cosmos efekt prepracovaný",
      "🎨 Bez bodiek a hviezdičiek naprieč efektmi",
      "🎨 Výraznejší Reverse Holo"
    ]
  },
  {
    "version": "0.9.18",
    "date": "2026-12-29",
    "changes": [
      "🎨 Vlastné efekty pre špeciálne verzie kariet v detaile",
      "✨ Pokémon",
      "📷 Rozpoznanie špeciálnych verzií"
    ]
  },
  {
    "version": "0.9.17",
    "date": "2026-12-29",
    "changes": [
      "📷 Časovanie zvuku skenu",
      "✨ Bez dvojitého zvuku",
      "✨ Nezávislé nastavenia"
    ]
  },
  {
    "version": "0.9.16",
    "date": "2026-12-29",
    "changes": [
      "📷 Oprava zvukov skenu",
      "📷 Efekty pri každom skene",
      "✨ Nastavenia"
    ]
  },
  {
    "version": "0.9.15",
    "date": "2026-12-29",
    "changes": [
      "🛠️ Oprava zlepených prefixov pri číslach a názvoch",
      "📷 Rýchlosť rýchle skenovanieu",
      "✨ Zvuky aplikácie"
    ]
  },
  {
    "version": "0.9.14",
    "date": "2026-12-29",
    "changes": [
      "✨ Rýchlejšia detekcia",
      "✨ Gengar 085/202",
      "✨ Nidorino 44/108"
    ]
  },
  {
    "version": "0.9.13",
    "date": "2026-12-29",
    "changes": [
      "✨ Presnejšie rozpoznanie okrajov karty",
      "📦 Výber viacerých kariet v balíku"
    ]
  },
  {
    "version": "0.9.12",
    "date": "2026-12-29",
    "changes": [
      "🛠️ Oprava orezania vrchu karty pri strieborných okrajoch"
    ]
  },
  {
    "version": "0.9.11",
    "date": "2026-12-27",
    "changes": [
      "✨ Výber prevedenia"
    ]
  },
  {
    "version": "0.9.10",
    "date": "2026-12-27",
    "changes": [
      "✨ Zhoda podľa celkového počtu je braná ako silná",
      "✨ Lepšie párovanie približných zhôd"
    ]
  },
  {
    "version": "0.9.9",
    "date": "2026-12-27",
    "changes": [
      "📷 Automatický sken používa automatické odfotenie v plnom rozlíšení",
      "✨ Stabilnejší trigger"
    ]
  },
  {
    "version": "0.9.8",
    "date": "2026-12-27",
    "changes": [
      "✨ Trainer karty a veľký nápis TRAINER",
      "✨ Okamžitý vyhľadávanie aj bez čísla karty",
      "🎨 Žiadne falošné výsledky z vizuálnej kontroly"
    ]
  },
  {
    "version": "0.9.7",
    "date": "2026-12-27",
    "changes": [
      "📷 Oprava čísla karty z rozpoznávanie textu",
      "✨ Hľadanie už nezahadzuje meno karty",
      "✨ Karty mimo anglického katalógu (Palossand S2 043/096)"
    ]
  },
  {
    "version": "0.9.6",
    "date": "2026-12-27",
    "changes": [
      "📷 Rýchle rozpoznanie hneď po vibrácii",
      "✨ Rýchlejší quick vyhľadávanie",
      "📷 Rýchlejší full rozpoznávanie textu záložná cesta"
    ]
  },
  {
    "version": "0.9.5",
    "date": "2026-12-27",
    "changes": [
      "✨ Badge hry na vlastnom vycentrovanom riadku",
      "📷 Skener"
    ]
  },
  {
    "version": "0.9.4",
    "date": "2026-12-27",
    "changes": [
      "📦 Badge hry už nezasahuje do názvu balíka",
      "💰 Ceny balíkov už neblikajú",
      "✨ Rýchlejšie obrázky"
    ]
  },
  {
    "version": "0.9.3",
    "date": "2026-12-26",
    "changes": [
      "🎨 Nové nastavenie „Efekty hier“",
      "✨ Herná identita",
      "🎨 Efekty v zoznamoch a hlavičkách"
    ]
  },
  {
    "version": "0.9.2",
    "date": "2026-12-26",
    "changes": [
      "✨ Kórejské karty sa už nezobrazujú ako anglické",
      "📷 Oprava rozpoznávanie textu čísla",
      "✨ Záložné hľadanie podľa kórejského názvu"
    ]
  },
  {
    "version": "0.9.1",
    "date": "2026-12-26",
    "changes": [
      "💰 Cenovka karty s overeným gradingom",
      "✨ Veľké sumy",
      "✨ Zarovnané spodné gradienty"
    ]
  },
  {
    "version": "0.9.0",
    "date": "2026-12-26",
    "changes": [
      "🃏 Usporiadanie ovládania decku",
      "✨ Farebné označenie",
      "🃏 Zoznam deckov v menu"
    ]
  },
  {
    "version": "0.8.26",
    "date": "2026-12-26",
    "changes": [
      "📦 Oprava pochopenia menu Balíky",
      "📦 Riadok Zbierka | Decky na hranie"
    ]
  },
  {
    "version": "0.8.25",
    "date": "2026-12-26",
    "changes": [
      "🃏 Deck builder doladenie",
      "📦 Výber balíka/decku"
    ]
  },
  {
    "version": "0.8.24",
    "date": "2026-12-26",
    "changes": [
      "🃏 MTG deck builder",
      "🃏 Sprievodca deckom"
    ]
  },
  {
    "version": "0.8.23",
    "date": "2026-12-26",
    "changes": [
      "✨ Kórejské karty",
      "💰 Cena karty hneď po naskenovaní"
    ]
  },
  {
    "version": "0.8.22",
    "date": "2026-12-26",
    "changes": [
      "✨ Čínske karty sa už neukladajú ako anglické"
    ]
  },
  {
    "version": "0.8.21",
    "date": "2026-12-26",
    "changes": [
      "📦 Zjednotený riadiaci riadok balíka",
      "💰 AI grading"
    ]
  },
  {
    "version": "0.8.20",
    "date": "2026-12-26",
    "changes": [
      "🔒 Bezpečnosť (vysoká)",
      "🔒 Bezpečnosť"
    ]
  },
  {
    "version": "0.8.19",
    "date": "2026-12-26",
    "changes": [
      "🤝 Zachované je správanie pôvodných výberových polí"
    ]
  },
  {
    "version": "0.8.18",
    "date": "2026-12-26",
    "changes": [
      "📦 Do balíka pribudol filter"
    ]
  },
  {
    "version": "0.8.17",
    "date": "2026-12-25",
    "changes": [
      "📦 Rýchlejšie otváranie veľkých balíkov",
      "📦 Do balíka pribudol filter/vyhľadávanie"
    ]
  },
  {
    "version": "0.8.16",
    "date": "2026-12-25",
    "changes": [
      "✨ Spoľahlivejšie načítanie cien MTG kariet",
      "💰 Presnejšia cena pre MTG karty"
    ]
  },
  {
    "version": "0.8.15",
    "date": "2026-12-25",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.8.14",
    "date": "2026-12-25",
    "changes": [
      "📷 Spoľahlivejšie skenovanie po dlhšom používaní",
      "📷 Po skenovaní sa čistejšie upratujú dočasné fotky"
    ]
  },
  {
    "version": "0.8.13",
    "date": "2026-12-25",
    "changes": [
      "📷 Live automatické skenovanie už nečaká na čitateľný názov",
      "✨ Ešte robustnejšie čítanie spodnej lišty"
    ]
  },
  {
    "version": "0.8.12",
    "date": "2026-12-25",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.8.11",
    "date": "2026-12-25",
    "changes": [
      "✨ Do okna Popis karty pribudlo tlačidlo Preložiť do slovenčiny"
    ]
  },
  {
    "version": "0.8.10",
    "date": "2026-12-25",
    "changes": [
      "✨ Pokémon"
    ]
  },
  {
    "version": "0.8.9",
    "date": "2026-12-25",
    "changes": [
      "🛠️ Opravená kontrola aktualizácií"
    ]
  },
  {
    "version": "0.8.8",
    "date": "2026-12-25",
    "changes": [
      "📷 Rýchlejšie čítanie čísla karty dole pri živom skenovaní"
    ]
  },
  {
    "version": "0.8.7",
    "date": "2026-12-25",
    "changes": [
      "🛠️ Oprava Forest #193 (HOB)"
    ]
  },
  {
    "version": "0.8.6",
    "date": "2026-12-25",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.8.5",
    "date": "2026-12-25",
    "changes": [
      "📷 Fotky z galérie v landscape režime a karty natočené nabok/naopak"
    ]
  },
  {
    "version": "0.8.4",
    "date": "2026-12-25",
    "changes": [
      "📷 Detekcia karty na fotkách z galérie / inej kamery"
    ]
  },
  {
    "version": "0.8.3",
    "date": "2026-12-25",
    "changes": [
      "✨ Perspektívna korekcia karty"
    ]
  },
  {
    "version": "0.8.2",
    "date": "2026-12-25",
    "changes": [
      "✨ Dlhé podržanie karty"
    ]
  },
  {
    "version": "0.8.1",
    "date": "2026-12-25",
    "changes": [
      "✨ Odoberanie kariet priamo zo zoznamu",
      "✨ Rovnaký dialóg na odobratie sa otvára aj z detailu karty."
    ]
  },
  {
    "version": "0.8.0",
    "date": "2026-12-24",
    "changes": [
      "📷 Skenovanie je bez spúšte",
      "📷 Skenovanie je rýchlejšie a neseka"
    ]
  },
  {
    "version": "0.7.0",
    "date": "2026-12-24",
    "changes": [
      "📷 Opravené skenovanie nových kariet",
      "✨ Spoľahlivejšie čítanie čísla karty"
    ]
  },
  {
    "version": "0.6.6",
    "date": "2026-12-13",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.6.5",
    "date": "2026-12-13",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.6.4",
    "date": "2026-12-13",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.6.3",
    "date": "2026-12-13",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.6.2",
    "date": "2026-12-13",
    "changes": [
      "🤝 Opravené Zdieľané",
      "✨ Výzva na doplnenie krajiny už netvrdí, že treba zapnúť objavenie."
    ]
  },
  {
    "version": "0.6.1",
    "date": "2026-12-13",
    "changes": [
      "📦 Pribudlo označenie „Mám záujem“ pri kartách v zdieľanom balíku."
    ]
  },
  {
    "version": "0.6.0",
    "date": "2026-12-13",
    "changes": [
      "✨ Pribudol prvotný sprievodca nastavením"
    ]
  },
  {
    "version": "0.5.7",
    "date": "2026-11-05",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.5.6",
    "date": "2026-11-05",
    "changes": [
      "💰 Opravená cena gradingu"
    ]
  },
  {
    "version": "0.5.5",
    "date": "2026-11-01",
    "changes": [
      "🎨 Glass glow karta je vrátená presne do predchádzajúceho vzhľadu."
    ]
  },
  {
    "version": "0.5.4",
    "date": "2026-11-01",
    "changes": [
      "🔒 Po uložení tokenu appka sama pokračuje na fotenie karty."
    ]
  },
  {
    "version": "0.5.3",
    "date": "2026-11-01",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.5.2",
    "date": "2026-11-01",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.5.1",
    "date": "2026-11-01",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.5.0",
    "date": "2026-11-01",
    "changes": [
      "🤖 Nové AI ohodnotenie karty",
      "🎨 Kontrola fotky pred AI hodnotením"
    ]
  },
  {
    "version": "0.4.6",
    "date": "2026-10-31",
    "changes": [
      "💰 Všetky ceny a súčty sú v eurách, symbol € je za číslom."
    ]
  },
  {
    "version": "0.4.5",
    "date": "2026-10-31",
    "changes": [
      "⚡ Výrazné zrýchlenie Glass témy"
    ]
  },
  {
    "version": "0.4.4",
    "date": "2026-10-31",
    "changes": [
      "🎨 Pribudla téma Glass inšpirovaná priehľadným iPhone sklom."
    ]
  },
  {
    "version": "0.4.3",
    "date": "2026-10-31",
    "changes": [
      "🎨 Poke má energický červeno-žltý efekt drahých kariet."
    ]
  },
  {
    "version": "0.4.2",
    "date": "2026-10-31",
    "changes": [
      "📷 Poke a Magic majú rarity rámiky a výraznejšie menovky kariet."
    ]
  },
  {
    "version": "0.4.1",
    "date": "2026-10-31",
    "changes": [
      "🎨 Štyri témy",
      "🎨 Klasika zachováva pôvodný vzhľad"
    ]
  },
  {
    "version": "0.3.22",
    "date": "2026-10-31",
    "changes": [
      "💰 Výber vizuálu karty je väčší a presunutý dole vedľa typu a ceny.",
      "📦 Názov balíka v hlavičke je väčší a výraznejší."
    ]
  },
  {
    "version": "0.3.21",
    "date": "2026-10-31",
    "changes": [
      "📷 Skener je opäť jednoduchý pevný rámik 63"
    ]
  },
  {
    "version": "0.3.20",
    "date": "2026-10-31",
    "changes": [
      "💰 Výber mení Normal / Holo / Reverse Holo, cenu a obrázok variantu."
    ]
  },
  {
    "version": "0.3.19",
    "date": "2026-10-31",
    "changes": [
      "📷 Pridané viac variantov výrezu a záložné rozpoznávanie textu.",
      "✨ Detekcia karty kontroluje pomer strán 63"
    ]
  },
  {
    "version": "0.3.18",
    "date": "2026-10-31",
    "changes": [
      "📷 Skener je celý na šírku aj výšku obrazovky, bez čiernych pásov.",
      "📷 Výraznejší neonový rámik s rohovými akcentmi a stmavením okolia."
    ]
  },
  {
    "version": "0.3.17",
    "date": "2026-10-31",
    "changes": [
      "📷 Skener má dynamický rámik, ktorý sleduje obrys karty.",
      "✨ Automatické zachytenie, keď je karta zaostrená a stabilná."
    ]
  },
  {
    "version": "0.3.16",
    "date": "2026-10-31",
    "changes": [
      "🤝 Pribudla možnosť zmazať účet a všetky zdieľané dáta.",
      "💰 Externé odkazy sa otvárajú v samostatnom prehliadači"
    ]
  },
  {
    "version": "0.3.15",
    "date": "2026-10-29",
    "changes": [
      "📦 Ikonky nastavení a obnovy cien sú hore; názov balíka, ..",
      "🤝 Like srdce je širšie."
    ]
  },
  {
    "version": "0.3.14",
    "date": "2026-10-29",
    "changes": [
      "💰 Názov balíka a cena sú v jednom riadku, tlačidlo .."
    ]
  },
  {
    "version": "0.3.13",
    "date": "2026-10-29",
    "changes": [
      "💰 Názov balíka a cena sú v jednom riadku, tlačidlo .."
    ]
  },
  {
    "version": "0.3.12",
    "date": "2026-10-29",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.3.11",
    "date": "2026-10-29",
    "changes": [
      "🤝 Zdieľaný detail karty obsahuje rovnaké údaje ako môj detail"
    ]
  },
  {
    "version": "0.3.10",
    "date": "2026-10-29",
    "changes": [
      "🛠️ Opravené prevedenie kariet"
    ]
  },
  {
    "version": "0.3.9",
    "date": "2026-10-29",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.3.8",
    "date": "2026-10-29",
    "changes": [
      "✨ Menšie opravy a vylepšenia"
    ]
  },
  {
    "version": "0.3.7",
    "date": "2026-10-29",
    "changes": [
      "🤝 Pri mojom profile pribudla ikonka Môj QR kód.",
      "🤝 Opravené načítanie QR z webového odkazu v appke."
    ]
  },
  {
    "version": "0.3.6",
    "date": "2026-10-29",
    "changes": [
      "✨ Moderné výberové okno radenia kariet namiesto natívneho selectu.",
      "📄 Zálohy sa ukladajú do Downloads/Raritio."
    ]
  },
  {
    "version": "0.3.5",
    "date": "2026-10-29",
    "changes": [
      "🤝 Opravené pridávanie a odoberanie kamošov.",
      "✨ Manuálna kontrola aktualizácií v Nastaveniach."
    ]
  },
  {
    "version": "0.3.4",
    "date": "2026-10-29",
    "changes": [
      "🎨 Rebrand z Holodex TCG na Raritio.",
      "🎨 Nová ikona aplikácie."
    ]
  }
];
