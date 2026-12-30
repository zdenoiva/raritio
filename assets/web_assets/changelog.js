// Generated from CHANGELOG.md by tool/generate_changelog_js.py.
window.RARITIO_CHANGELOG = [
  {
    "version": "0.9.29",
    "date": "2026-12-30",
    "changes": [
      "Oprava ceny Holo kariet so starších sád (napr. Gengar 11/110 z Legendary Collection): Cardmarket pri kartách, ktorých základný print je Holo a existuje aj Reverse Holo, ukladá bežnú Holo cenu do avg/trend a Reverse Holo do avg-holo/trend-holo. Aplikácia pre Holo omylom používala avg-holo, preto Gengar ukazoval 1 900 € (cena Reverse Holo) namiesto správnych cca 240 €. Teraz Holo používa základnú cenu (240 €) a Reverse Holo zostáva 1 900 €; rovnako sa opravia ďalšie staré Holo karty s Reverse Holo variantom.",
      "Automatická oprava uložených cien: po aktualizácii sa raz automaticky prepočítajú Holo karty a aktualizuje sa aj cena v ponuke prevedenia, aby výber Holo/Reverse v detaile už nevrátil starú hodnotu.",
      "Jemnejší Holo a Reverse Holo efekt v detaile karty: lesk a odlesky sú výrazne jemnejšie (nižšia priehľadnosť, screen namiesto color-dodge, jemnejšie čiary a rám), takže karta už nepôsobí vyblednuto a zostáva čitateľná.",
      "Testy: 135 Flutter testov, flutter analyze bez chýb (42 pôvodných info lintov); live test overil Gengar Holo = 240 €, Reverse Holo = 1 900 € a refresh cien; browserový test overil automatické prepočítanie Holo karty a synchronizáciu ceny v variantoch."
    ]
  },
  {
    "version": "0.9.28",
    "date": "2026-12-30",
    "changes": [
      "Chýbajúce ceny z CSV: kórejské karty (napr. SV6a) už dostanú cenu cez zodpovedajúci japonský TCGdex print (Cardmarket, EUR). Pre anglické karty, ktorým TCGdex neuvádza cenu (napr. Blaine’s Last Stand z Dragon Majesty), je pridaný záložný zdroj TCGCSV (TCGplayer, USD, prepočet na EUR). Karty z Pokémon TCG Pocket (Genetic Apex, Mega Rising) a čínske súpravy CSV5C/CSV8C zostávajú bez ceny, pretože ich Cardmarket ani TCGplayer nepredáva/neindexuje.",
      "Tlačidlo „Nahor“: pri scrollovaní v zozname kariet sa v strede nad spodnou navigáciou zobrazí polopriehľadné tlačidlo v farbe aktuálnej témy; klik vráti na začiatok (so smooth scrollom, pri redukovanom pohybe skokom).",
      "Štart bez bliknutia prázdneho balíka: kým Flutter nenačíta uložený stav, zobrazuje sa spinner „Načítavam karty…“; prázdny stav „Žiadne karty“ sa ukáže až po načítaní (alebo keď je balík naozaj prázdny). Hlavička a ovládacie prvky tiež čakajú na načítanie.",
      "Testy: 135 Flutter testov, flutter analyze bez chýb (42 pôvodných info lintov); browserový test overil načítavanie, skrytie prázdneho stavu, tlačidlo Nahor, zoradenie zero-price kariet na začiatok refresh fronty a zdroj/cenu zo záložného zdroja."
    ]
  },
  {
    "version": "0.9.27",
    "date": "2026-12-30",
    "changes": [
      "Cenový filter v presune/kopírovaní: pri „Cena je menej alebo rovnako (≤)“ sa teraz zahrnú aj karty bez ceny (počítajú sa ako 0 €). Pri „viac alebo rovnako“ a „rovná sa“ s kladnou sumou sa karty bez ceny naďalej nezapočítavajú. Hranice na centy zostávajú.",
      "Chýbajúce ceny kariet: karty s cenou 0 € idú pri aktualizácii cien na začiatok fronty, aby sa doplnili hneď po štarte; ak konkrétne prevedenie nemá vlastnú cenu, použije sa cena základného printu a staré karty bez vyplneného prevedenia sa už párujú ako Normal. (Kórejské a čínske katalógové karty naďalej nemajú cenový endpoint.)",
      "Výkon a blikanie počas aktualizácie cien: strážny časovač sa predlžuje s každou doručenou cenou, takže pri 800 kartách už refresh nepreruší po 60 s a neprekresľuje zoznam balíkov pri každej karte. Ukladanie stavu a histórie prebehne až na konci, aktualizácie dlaždíc sú zlúčené do jedného animation frame a menia DOM iba vtedy, keď sa hodnota naozaj zmení. Odstránená je aj zbytočná 180 ms pauza v natívnom rade cien (Throttle služby stačí), takže refresh 800 kariet je približne dvakrát rýchlejší.",
      "Nastavenia balíka: odstránená je sekcia „Presunúť podľa typu“ (presun je v „Presunúť alebo skopírovať karty…“). Pribudol Export balíka vždy v poradí zoradenia balíka:",
      "CSV – stĺpce Poradie, Karta, Hra, Edícia, Kód edície, Číslo, Jazyk, Rarita, Prevedenie, Kusy, Cena za kus (EUR), Celková cena (EUR), Zdroj ceny a Grading; UTF-8 s BOM, stredník a desatinná čiarka pre Excel.",
      "PDF – karty ako obrázky na A4 (4 × 3 karty na stranu) s názvom, edíciou, číslom, prevedením, kusmi a cenami; vlastné fotky aj katalógové obrázky, priebeh prípravy a zdieľanie/uloženie cez Android share.",
      "Testy: 135 Flutter testov (vrátane PDF exportu), browserový test cenového filtra s kartami bez ceny, CSV/PDF poradia a dávkového refreshu; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.26",
    "date": "2026-12-30",
    "changes": [
      "Oprava zadávania ceny s desatinnou čiarkou: pole sumy v cenovom filtri už nie je type=\"number\" (na mobilnej klávesnici sa čiarka odstraňovala a z „0,11“ vzniklo „011“ = 11 €, preto sa presunulo takmer všetko). Teraz je to textové pole s desatinnou klávesnicou, ktoré prijíma 0,11 aj 0.11, toleruje medzery a symbol € a automaticky prevádza na správne číslo (vrátane tisícových oddeľovačov).",
      "Bezpečná validácia: prázdna alebo neplatná suma pri zapnutom cenovom filtri už nezodpovedá všetkým kartám – zobrazí sa výzva na zadanie sumy a tlačidlá Presunúť/Skopírovať sú zablokované. Neplatnú sumu odmietne aj samotná akcia.",
      "Testy: browserový test overil 0,11, 0.11, 0,11 €, hraničné hodnoty, neplatný aj prázdny vstup a kopírovanie filtrovaných kariet; 134 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.25",
    "date": "2026-12-30",
    "changes": [
      "Cenový filter v presune/kopírovaní je inkluzívny: možnosti sú teraz „Cena je menej alebo rovnako (≤)“, „Cena je viac alebo rovnako (≥)“ a „Cena sa rovná (=)“. Napr. pri „viac alebo rovnako“ a sume 1 € sa zahrnú aj karty s cenou presne 1,00 € a všetky drahšie; pri „menej alebo rovnako“ sa zahrnie aj presná hodnota sumy. Porovnáva sa na centy.",
      "Testy: browserový test overil hraničné hodnoty (5 €, 4,99 €, 5,01 €, 1 €) pre všetky tri režimy; 134 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.24",
    "date": "2026-12-30",
    "changes": [
      "Filtrovanie podľa ceny v okne „Presunúť alebo skopírovať karty“: pribudol filter Cena karty s voľbami „Cena je menej ako“, „Cena je viac ako“ a „Cena sa rovná“ + vstup pre sumu v €. Funguje spolu s ostatnými filtrami (hra, farba/typ, edícia, text) a počet záznamov/ks sa okamžite prepočíta. Pri rovnosti sa porovnáva na centy, ceny v USD sa prepočítajú na EUR a karty bez ceny sa do kladného cenového filtra nezapočítajú.",
      "Testy: browserový test overil všetky tri porovnania, hraničné hodnoty, prázdnu sumu aj kopírovanie filtrovaných kariet; 134 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.23",
    "date": "2026-12-30",
    "changes": [
      "Tepig 13/25 (McDonald's Collection 2021) a ďalšie McDonald's sety: TCGdex nemá obrázky pre tieto sety a TCGplayer variantný obrázok bol nespoľahlivý. Fallback teraz mapuje 2021swsh → mcd21 (a ďalšie 2011bw→mcd11, 2012bw→mcd12, 2016xy→mcd16, 2019sm→mcd19, 2022swsh→mcd22) a načíta oficiálny obrázok z images.pokemontcg.io.",
      "Výkon skenera: pri platnom anglickom/latinskom názve bez čísla (napr. live hint „Tepig“ s viacerými tlačami) sa už nespúšťajú zbytočné kórejské a čínske rescue OCR passy – scanner prejde priamo na plné still OCR, ktoré prečíta číslo a vyberie presnú tlač. Bežná rýchla cesta pre karty s číslom zostáva bez zmeny.",
      "Testy: 134 Flutter testov vrátane mapovania McDonald's set ID; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.22",
    "date": "2026-12-30",
    "changes": [
      "Automatické orezanie vlastnej fotky karty: pri odfotení vlastnej karty sa už neukladá celá fotka. Appka najprv deteguje kartu a perspektívne ju vyrovná/oreže na čistý 2.5 : 3.5 obrázok karty (s malým okrajom, aby sa neorezali rohy a rám). Ak sa karta nedá detegovať, použije sa presný výrez rámika zo skenera (vrátane korekcie BoxFit.cover) a až nakoniec pôvodný stredový výrez.",
      "Rovnaké správanie pre fotku z galérie: vlastná fotka vybraná z galérie sa tiež oreže podľa nájdenej karty, prípadne stredovým výrezom.",
      "Výkon: spracovanie fotky (dekódovanie, detekcia, warp a JPEG) beží v izoláte, takže neblokuje UI.",
      "Kórejský skener – okamžité výsledky podľa názvu: keď live OCR prečíta kórejský názov bez čísla (napr. 땅을기는날개), appka už nečaká na pomalé celé OCR, ale okamžite vráti presné kórejské tlače z kórejského katalógu (vrátane SV6a 026/064). Ak by celé OCR zlyhalo alebo vybralo zlý CJK jazyk, použije sa kórejský live hint ako záložná cesta.",
      "Obrázky pre karty chýbajúce v TCGdex (Dragon Majesty / Shining Legends a pod.): TCGdex nemá obrázky pre niektoré sety ako sm7.5 (Dragon Majesty – Heatmor, Corsola) či sm3.5 (Shining Legends – Litten). Fallback na Pokémon TCG API teraz mapuje odlišné set ID (napr. sm7.5 → sm75, sm3.5 → sm35, swsh4.5 → swsh45, sv03.5 → sv3pt5) a načíta obrázok priamo z images.pokemontcg.io.",
      "Testy: 134 Flutter testov (vrátane nových testov pre detekciu karty, frame fallback, základný výrez a mapovanie set ID obrázkov); flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.21",
    "date": "2026-12-30",
    "changes": [
      "Oprava kórejskej karty (땅을기는날개 SV6a 026/064): parser názvu teraz odstráni kórejské/čínske/japonské štítky fázy a vzoru zlepené s titulkom (기본, 1진화, 2진화, 고대, 미래, 테라, たねポケモン, 基礎…). Kórejská katalógová služba skúša aj varianty názvu bez týchto štítkov a pri hľadaní len podľa názvu overuje presnú zhodu mena karty, takže nezobrazí nesúvisiace výsledky.",
      "Spoľahlivejšie kórejské vyhľadávanie: pri chýbajúcom sete/čísle už name-only hľadanie nevracia prázdne pole, ale presné zhody (napr. viac tlačí karty 땅을기는날개); pri známom sete+čísle sa vracia hneď presná tlač.",
      "Záložná cesta cez japonský katalóg: ak kórejská databáza kartu neobsahuje, appka skúsi rovnaký setový kód + číslo v japonskom TCGdex (zdieľané kódy ako SV6a); resolveSetId je case-insensitive pre sety, ktorých ID je zároveň tlačený kód.",
      "Live sken: slabý výsledok pre Hangul hint (bez presnej zhody) už nevráti nesprávne staršie kórejské tlače, ale nechá prebehnúť plné OCR a presné katalógové hľadanie.",
      "Oprava prepínania prevedení (Cracked Ice a pod.): pri prepnutí na špeciálny foil (napr. Alolan Ninetales sm3-28 → Holo – Cracked Ice) už appka nezobrazí cudziu kartu (TCGplayer variantný obrázok odkazoval na Lycanroca) – všetky prevedenia karty používajú jej kanonický TCGdex obrázok. Ak variant nemá vlastnú cenu (napr. Cracked Ice), namiesto neznámej ceny sa použije cena základného tlače karty. Opravené aj pre už uložené karty v zbierke.",
      "Testy: 131 Flutter testov (vrátane nových regresných testov pre 기본/고대 titulky a kórejské name-only hľadanie) + browserový test prepínania variantov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.20",
    "date": "2026-12-30",
    "changes": [
      "Oprava rozloženia nastavení: chýbajúca zátvorka v CSS spôsobila, že sa témy v Nastaveniach zobrazovali v jednom stĺpci. Obnovené pôvodné dvojstĺpcové usporiadanie (Klasika | Poke, Magic | Stone, Glass na celú šírku) a poradie tém. Z popisu Glass odstránená zmienka o iPhone („Priesvitný sklenený vzhľad“).",
      "Plynulejšie skrolovanie pri veľa kartách: zjednodušené pozadia tém Glass a Poke, znížený počet a veľkosť tieňov na kartách, odstránené prekryvné pseudo-vrstvy a zbytočné will-change na kartách. Glass karty majú kompaktnejší nepriehľadný základ a počas aktívneho skrolovania sa pozastavia dekoratívne animácie kariet.",
      "Oprava skákania karty v detaile: natáčanie už nepoužíva Eulerove uhly beta/gamma (ktoré pri kolmo držanom mobile trpia gimbal lockom), ale relatívnu orientáciu cez kvaternióny. Pridaná mŕtva zóna proti chveniu ruky a plynulé vyhladzovanie cez requestAnimationFrame; odstránený CSS transform transition, ktorý spôsoboval oneskorené/trhavé prechody.",
      "Reverse Holo jemnejší: hlavný holografický lesk je opäť cez celú kartu ako pri Holo (aby neprekážal pri čítaní karty) a jemná geometrická štruktúra zostala len po krajoch, stlmená a bez výrazného bieleho rámu.",
      "Testy: 128 Flutter testov; browserové overenie obnoveného gridu tém, mapovania efektov aj stability náklonu pri beta=90°."
    ]
  },
  {
    "version": "0.9.19",
    "date": "2026-12-29",
    "changes": [
      "Cosmos efekt prepracovaný: odstránené drobné hviezdičky/bodky, namiesto nich plynulé modro-fialové nebula gradienty. Odstránená aj kontinuálna animácia a viac vrstiev – efekt je čistejší a výrazne šetrnejší na výkon mobilu.",
      "Bez bodiek a hviezdičiek naprieč efektmi: odstránené bodkové vrstvy z Foil, Rainbow, Surge a ďalších efektov; odstránená centrálna „hviezdička“ sledujúca prst/kurzor. Showcase rohy sú riešené linkami namiesto bodiek a Retro používa jemné vlákna namiesto bodkového zrna.",
      "Výraznejší Reverse Holo: jasnejší holografický rám, hustejší vzor, silnejší vnútorný a vonkajší glow a tenký dúhový prstenec po obvode – viditeľný aj na mobile.",
      "Foil na Full Art: Full Art karty s foilom (aj etched) dostali nový výraznejší fullfoil efekt s bohatším holografickým leskom, farebnými odleskmi a pomalým svetelným preletom. Full Art bez foila zostáva v režime Borderless.",
      "Testy: browserový test mapovania efektov 9/9; 128 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.18",
    "date": "2026-12-29",
    "changes": [
      "Vlastné efekty pre špeciálne verzie kariet v detaile: namiesto jedného spoločného holografického lesku má každý typ svoj vlastný efekt v CSS vrstvách nad obrázkom karty (bez nových obrázkov a bez vplyvu na skenovanie).",
      "Pokémon: Holo, Reverse Holo (lesk len na ráme), Poké Ball Reverse (červený pulz + vzor), Master Ball Reverse (fialová aurória + orbitálne kruhy), Cosmos (hviezdna obloha s paralaxou), Cracked Ice (ľadové črepiny), Texture (reliéfne rebrovanie), Rainbow Rare (dúhový prism), Gold (brúsené zlato), Etched (laserová rytina). Galaxy/Sparkle mapujú na Cosmos.",
      "MTG: Foil (strieborno-modrý lesk so štvrocípym odleskom), Etched Foil, Surge Foil (elektrická plazma), Showcase (ornamentálny zlatý rám), Borderless (vznášajúca sa karta so svietiacim okrajom), Extended Art (aura presahujúca rám), Retro Frame (vintage papier), Gilded (zlaté zdobenie).",
      "Rozpoznanie špeciálnych verzií: efekty sa vyberajú podľa finish, štítku variantu (Poké Ball / Master Ball / Cracked Ice…), MTG treatment, border_color, frame_effects, promo_types a retro rámu. MTG dáta z Scryfallu teraz obsahujú aj promoTypes, frameEffects, scryfallFrame, borderColor a layout.",
      "Nastavenia: efekty rešpektujú „Holo effect“ a prefers-reduced-motion; vysokohodnotná žiara a „Efekt drahých kariet“ fungujú ďalej ako predtým.",
      "Testy: 128 Flutter testov; browserový test overil 21 prípadov mapovania efektov vrátane skrytia cez nastavenie; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.17",
    "date": "2026-12-29",
    "changes": [
      "Časovanie zvuku skenu: prvotný jemný tón sa prehrá hneď na začiatku načítania karty, súčasne s vibráciou (po zachytení karty), nie až po rozpoznaní. Následne sa ukáže jemný efekt a pri drahších kartách príde bonusový zvuk aj výraznejší efekt.",
      "Bez dvojitého zvuku: bežná karta už po načítaní neprehrá druhý tón; zvuk dostane iba raz pri štarte a bonusový zvuk len pri kartách nad polovicou prahu / prahom.",
      "Nezávislé nastavenia: vypnutie „Efekt drahých kariet“ už neovplyvňuje zvukový bonus; zvuky riadi „Zvuky aplikácie“ a efekty „Efekt drahých kariet“.",
      "Testy: 128 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.16",
    "date": "2026-12-29",
    "changes": [
      "Oprava zvukov skenu: zvuky teraz idú cez multimediálny kanál (nezmlknú pri tichom/režime vibrácií ako systémové zvuky), sú výraznejšie a dlhšie – jemný krátky tón pre Pokémon aj MTG, výraznejší pri drahších kartách. Pridaná aj jemná haptická odozva.",
      "Efekty pri každom skene: každé úspešné naskenovanie karty teraz ukáže jemný farebný prelet a iskru v rámiku (predtým bol efekt len pri kartách nad polovicou prahu, takže bežné karty vyzerali bez efektu). Karty nad polovicou prahu majú stredný efekt, karty nad prahom výrazný efekt s lúčmi, prstencom a väčším množstvom iskier.",
      "Nastavenia: „Zvuky aplikácie“ je teraz umiestnené nad „Efekt drahých kariet“.",
      "Testy: 128 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.15",
    "date": "2026-12-29",
    "changes": [
      "Oprava zlepených prefixov pri číslach a názvoch: regulation/set písmená pred lomítkom (D085/202, SSPEN013/191) sa odstránia z čísla karty a zlepené štítky (BASIGRellor, BASICKoraidon) z názvu. Opravuje Rellor 013/191 aj Koraidon 116/191 a ďalšie karty s podobným OCR výstupom.",
      "Rýchlosť live skenu: live preview používa rýchly RGB gradient, zatiaľ čo plná ostrová detekcia využíva viac-kanálový gradient + padding; odstránilo sa zdržanie ~1 s z predchádzajúcej verzie.",
      "Zvuky aplikácie: nové nastavenie „Zvuky aplikácie“ (predvolene zapnuté, dá sa vypnúť). Po naskenovaní karty prehrá jemný krátky zvuk – iný pre Pokémon a iný pre MTG (syntetizované priamo v appke, bez externých súborov).",
      "Špeciálny efekt pri drahých kartách: ak cena karty dosiahne „Prah efektu“, spustí sa výraznejší zvuk aj animovaný efekt (Pokémon: zlato-modré iskry/lúče, MTG: zlato-tealové runy/diamanty). Ak je cena nad polovicou prahu, efekt a zvuk sú jemnejšie/nenápadnejšie. Rešpektuje nastavenia „Zvuky aplikácie“ a „Efekt drahých kariet“.",
      "Testy: 127 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.14",
    "date": "2026-12-29",
    "changes": [
      "Rýchlejšia detekcia: viac-kanálový gradient je prepočítaný inline bez pomocných funkcií a extra bufferov (nažívo na každom frame), auto-shutter sa spustí už pri prvom platnom prečítaní názvu bez čakania na ďalšie framy. Fáza rozpoznávania je opäť rýchlejšia.",
      "Gengar 085/202: číslo bez lomítka so zlepenou regulation značkou (D0851202★) sa správne obnoví na 085/202 → Sword & Shield swsh1-85.",
      "Nidorino 44/108: z názvu sa odstráni starý level (LV.25, OCR často 1v.25) → Nidorino sa nájde v XY Evolutions xy12-44 podľa čísla a počtu kariet.",
      "Overené aj Koraidon sv08-116 a Barbaracle me03-043 na nových fotkách.",
      "Testy: 126 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.13",
    "date": "2026-12-29",
    "changes": [
      "Viac-kanálová detekcia hrán karty: detektor počíta hrany nielen z RGB, ale aj z chromatiky a sýtosti (opponentné kanály + saturation), s preferenciou vonkajšej hrany karty. Lepšie to zvláda sivé/strieborné rámy na svetlom podklade a nezamieňa ich s vnútorným rámom.",
      "Fallback OCR názvu iba pri zlyhaní: ak hlavné OCR prečíta číslo karty, ale nie názov (odlesk, vyblednutý titul), spustí sa jeden cielený kontrastný OCR pass na horný title band. Pri bežnej karte sa nič navyše nespúšťa, takže rýchlosť ostáva rovnaká.",
      "Výber viacerých kariet v balíku: podržanie karty prstom zapne režim výberu a označí kartu; ďalšie ťuknutia karty pridávajú/odoberajú z výberu (namiesto otvorenia detailu). Zobrazí sa lišta s počtom vybraných kariet a akciami Všetko zmazať (s potvrdením), Skopírovať… a Presunúť… do iného balíka. Po akcii sa výber automaticky ukončí, funguje aj Zrušiť a systémové späť.",
      "Testy: 125 Flutter testov, 16/16 browser testov výberu kariet; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.12",
    "date": "2026-12-29",
    "changes": [
      "Oprava orezania vrchu karty pri strieborných okrajoch: detektor karty na svetlom podklade často zachytil vnútorný rám namiesto vonkajšieho okraja a warp odstrihol celý riadok s názvom a HP (Marill, Castform, Koraidon a ďalšie karty s sivým/strieborným rámom). Warp pre OCR aj live skener má teraz bezpečnostný margin (13 % hore, 2,5 % boky, 3 % dole), takže titul a číslo karty ostávajú v zábere.",
      "Fuzzy štítky kariet: rozšírené rozpoznávanie OCR variantov BASIC/BASIG, TRAINER/TRAINE, ANCIENT/Anclent, aby sa za názov karty nevybral omylom štítok alebo badge.",
      "Testy: 125 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.11",
    "date": "2026-12-27",
    "changes": [
      "Reverse Holo / Holo podľa cien, keď TCGdex variants chýbajú: appka si prevedenia doplní aj z pricing dát – ak TCGplayer obsahuje reverse-holofoil alebo holofoil a TCGdex variants / variants_detailed ich neuvádza, variant sa pridá aj s cenou. Opravuje celý Sun & Moon base set (napr. Golbat 55/149 ako Reverse Holo, Tauros GX 100/149 ako Holo).",
      "Výber prevedenia: Golbat 55/149 tak už ponúkne Normal aj Reverse Holo (s cenou Cardmarket/TCGplayer), namiesto iba Normal.",
      "Testy: 124 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.10",
    "date": "2026-12-27",
    "changes": [
      "Filter podľa počtu kariet (/203, /163, …): katalógové hľadanie teraz využíva aj celkový počet kariet v sete. Pri čísle 129/203 tak ostane iba karta zo setu s oficiálne 203 kartami (Slakoth – Evolving Skies), namiesto všetkých kariet s číslom 129 z najnovších setov; pri 113/163 sa nájde Lickitung – Battle Styles aj vtedy, keď OCR prečíta chybné číslo alebo vynechá názov. Prednosť má oficiálny počet, total je záložný.",
      "Zhoda podľa celkového počtu je braná ako silná: ak po filtrovaní ostane jediný kandidát, ktorý sedí na meno/číslo aj počet kariet, appka ho zobrazí ako presný výsledok bez zbytočného štítku „Približná zhoda“.",
      "Lepšie párovanie približných zhôd: equivalentPrintingScore berie do úvahy aj ilustrátora a regulation mark (E, F, …), a na porovnanie sa použije až 30 kariet rovnakého mena (predtým 16), takže sa nestratí správny printing ako Lickitung – Battle Styles.",
      "Migrácia cache setov: existujúca staršia cache dostane počty kariet jedným /sets requestom bez zbytočného načítavania všetkých setov.",
      "Testy: 123 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.9",
    "date": "2026-12-27",
    "changes": [
      "Automatický sken používa auto-shutter v plnom rozlíšení: live stream už slúži len na detekciu karty v zábere; keď ju zachytí, automaticky spraví ostrú fotku rovnako ako tlačidlo odfotenia a na rozpoznanie použije rovnaký plný pipeline. Odpadá pomalé a nepresné OCR zo 600 px live framu, ktoré spôsobovalo 3–4 s fázu Rozpoznávam kartu… a chyby typu Power Spray.",
      "Stabilnejší trigger: auto-shutter počká na druhé zhodné čítanie alebo na kartu detegovanú vo viacerých framoch s platným názvom, aby fotil ustálený a zaostrený záber. Live frame ostáva len ako núdzový fallback, keď takePicture() zlyhá.",
      "Testy: 122 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.8",
    "date": "2026-12-27",
    "changes": [
      "Trainer karty a veľký nápis TRAINER: OCR často prečíta dekoratívny nadpis TRAINER ako TRANER / TRAINFR, ktorý parser bral ako názov karty. Teraz sa takéto varianty štítkov (TRAINER, BASIC, STAGE, ENERGY, SUPPORTER…) rozpoznajú ako výbava karty a preskočia; vyberie sa skutočný názov pod nimi (napr. Power Spray) vrátane zlepeného tvaru TRANER Power Spray.",
      "Okamžitý lookup aj bez čísla karty: ak live OCR prečíta iba názov a katalóg preň má jediný printing (Power Spray → Platinum 117/127), appka ho vyhľadá hneď z prvého čítania bez čakania na číslo alebo plný fallback. Pri viacerých printingoch pokračuje výberom kandidátov.",
      "Žiadne falošné výsledky z vizuálneho fallbacku: pri latinskej karte s reálnym OCR textom sa už nespúšťa kórejské/čínske OCR ani DINOv2 fallback – ten pri Power Spray vrátil nesúvisiace karty (Servine/Victini z Black Bolt). Appka teraz buď nájde správnu kartu podľa názvu, alebo ukáže neúspech namiesto nesprávnej karty; fallback ostáva len pre CJK alebo prázdne/nečitateľné OCR.",
      "Testy: 122 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.7",
    "date": "2026-12-27",
    "changes": [
      "Oprava čísla karty z OCR: lomítko prečítané ako „1“ sa obnoví (Gourgeist 0771203★ → 077/203, Skrelp 631122 → 63/122), raritná bodka ako koncová nula sa oreže (63/1220 → 63/122), rovnako sa čistia zlepené štítky STAGE1Gourgeist / BASICSkrelp.",
      "Hľadanie už nezahadzuje meno karty: pri neúspešnom meno + číslo sa už nespustí number-only hľadanie cez všetky sety (ktoré pri Palossandovi vracalo 144 cudzích kariet), ale vrátia sa printingy podľa mena; fuzzy oprava OCR názvov (Skelp/Skreip → Skrelp, Gourge1st → Gourgeist) sa spustí len po neúspešnom presnom hľadaní.",
      "Karty mimo anglického katalógu (Palossand S2 043/096): keď presné číslo neexistuje, ale meno sedí, appka porovná HP, stupeň, evolúciu a útoky z OCR s kandidátmi a vyberie najbližší oficiálny anglický ekvivalent (Palossand → Rebel Clash 082/192) s označením „Približná zhoda – anglický ekvivalent“.",
      "Rýchlejší live fallback bez ostrej fotky: plné OCR po zlyhaní quick lookupu použije už orezaný live frame (600 px) namiesto takePicture; ostrá fotka sa spraví iba vtedy, keď je live frame nečitateľný. Pre rozpoznaný latinský názov sa už nespúšťa pomalé kórejské/čínske OCR (to ostáva pre CJK alebo nečitateľný text).",
      "Stavový rám skenera (pri zapnutých Efektoch hier): červený = hľadá kartu, oranžový = číta kartu, zelený = potvrdený výsledok; herný lúč ostáva vo farbe hry.",
      "Testy: 121 Flutter testov; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.6",
    "date": "2026-12-27",
    "changes": [
      "Rýchle rozpoznanie hneď po vibrácii: keď live OCR prečíta meno + číslo karty, skener už nerobí ostrú fotku ani nečaká na zastavenie streamu. Okamžite spustí katalógové hľadanie (Hľadám v katalógu…) a posledný live frame si nechá len ako záložný obrázok. Ostrá fotka + plné OCR sa spustia iba vtedy, keď rýchle hľadanie zlyhá (chýba číslo, krátky/neistý názov alebo CJK znaky).",
      "Rýchlejší quick lookup: max. 2 varianty dotazu namiesto 6, žiadne rescue Korean/Chinese OCR ani DINOv2 vizuálne párovanie v quick ceste, plus pamäťová cache úspešných lookupov pre opakované skenovanie tej istej karty.",
      "Rýchlejší full OCR fallback: názov a spodný pás sa čítajú paralelne (oddelený Latin recognizer), zápisy bez fsync a bottom-line retry sa robí len pri chýbajúcom čísle.",
      "UI skenera: počas rýchleho hľadania sa zobrazuje Hľadám v katalógu…, pri plnom OCR fallbacku Rozpoznávam kartu….",
      "Testy: 116 Flutter testov, 36/36 browser testov opráv, 47/47 Pokémon deck, 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský, 52/52 MTG deck builder, 13/13 grading ceny; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.5",
    "date": "2026-12-27",
    "changes": [
      "Badge hry na vlastnom vycentrovanom riadku: v pickeri balíkov a deckov je POKÉMON / MTG / MIX teraz v samostatnom riadku pod počtom kariet, vycentrovaný. Meno balíka má rezervovanú výšku na 2 riadky a meta riadok obsahuje len počet (+ Aktuálny), takže karty v pickeri sú rovnako vysoké a zarovnané aj pri rôzne dlhých názvoch a 555 kariet.",
      "Skener: odstránený text „Drž kartu v rámiku“, ktorý sa prekrýval s herným štítkom a cieľom skenovania. Pri rámiku ostáva len štítok → Balík: <názov> (a po pridaní karty jej potvrdenie).",
      "Testy: 116 Flutter testov, 36/36 browser testov opráv, 47/47 Pokémon deck, 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský, 52/52 MTG deck builder, 13/13 grading ceny; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.4",
    "date": "2026-12-27",
    "changes": [
      "Badge hry už nezasahuje do názvu balíka: v pickeri balíkov a deckov sa POKÉMON / MTG / MIX presunul do meta riadku pod názov. Názov má celú šírku (až 2 riadky), meta riadok sa vie zalomiť, takže sa zmestí aj 555 kariet · POKÉMON · Aktuálny. MIX badge je kompaktnejší.",
      "Ceny balíkov už neblikajú: počas hromadnej aktualizácie cien sa picker, súčet balíka ani prehľad nerenderujú pri každej jednej karte. Ceny kariet sa aktualizujú na mieste a po skončení celej aktualizácie sa raz prepočíta hodnota balíka a obnoví picker. Tým zmizlo blikanie kariet pri zapnutých Efektoch hier.",
      "Rýchlejšie obrázky: detail karty dostal prednačítavanie high-res obrázka (pri zobrazení karty, stlačení dlaždice aj v rámci lazy loadu) a okamžitý low-res placeholder, kým sa načíta ostrý obrázok. Zväčšený predstih lazy načítania dlaždíc.",
      "Cieľ skenovania: v skeneri je pri rámiku štítok → Balík: <názov> s aktuálnym balíkom v Zbierke. Skenované karty sa ukladajú vždy len do balíkov v Zbierke (nikdy automaticky do decku).",
      "Poslať balík: v Spravovať balík pribudla akcia Poslať balík — odošle kópiu celého balíka cez QR, kód, odkaz alebo Android share, prípadne ju pošle kamošom v Raritio. Kamoš dostane upozornenie, po kliknutí sa mu rovno otvorí obrazovka na prijatie a balík sa uloží ako jeho vlastný lokálny balík — bez odosielateľa, lajkov a väzby na pôvodcu. Kód je jednorazový, platí 7 dní; v pickeri je tlačidlo Prijať balík (kód / QR). Vyžaduje SQL migráciu supabase/2026-12-27_binder_transfer.sql.",
      "Sprievodca nastavením (5 krokov): krok Vzhľad obsahuje prepínač Efekty hier s náhľadom; nový krok Ako to funguje má 5 samostatných rámikov (skenovanie a cieľ balíka, balíky/ceny, decky, zdieľanie/lajky/ponuky, posielanie balíkov). Posledný krok ostal pôvodný a pribudol len riadok Pridať demo balík (12 ukážkových Pokémon + MTG kariet ako normálny vlastný balík). V Nastaveniach pribudla sekcia Pomoc a návod so sprievodcom a pridaním demo balíka.",
      "Nastavenia: Efekty hier sú nad Efekt drahých kariet, odstránená veta „Po vypnutí vyzerá všetko ako doteraz“ a v Záloha a obnova odstránená veta o starších zálohách chránených heslom.",
      "Oprava gyroskopu v detaile karty: pri každom otvorení detailu sa karta kalibruje na aktuálnu polohu telefónu (aj v ľahu), takže začína vzpriamene a náklon sa počíta až od tejto polohy; v predchádzajúcej verzii sa použila stará poloha a karta hneď naskočila vychýlená.",
      "Autosken rýchlejší: live framy sa spracúvajú v zmenšenom rozlíšení, menšie OCR pásy, súbory sa zapisujú paralelne bez fsync, spodný pás sa nečíta keď nie je karta v zábere, názvy sa porovnávajú fuzzy a stačí jedno silné čítanie s číslom, focus sa predsúva do stredu rámika a UI sa zmrazí okamžite. Spravovať balík má SVG ikony v štýle appky a popisy bez časti za pomlčkou.",
      "Testy: 116 Flutter testov, 35/35 nových browser testov opráv, 47/47 Pokémon deck, 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský, 52/52 MTG deck builder, 13/13 grading ceny; flutter analyze bez chýb (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.3",
    "date": "2026-12-26",
    "changes": [
      "Nové nastavenie „Efekty hier“: jemné odlíšenie MTG a Pokémona v celej appke — v balíkoch, deckoch, hlavičkách aj skeneri. Predvolene zapnuté; po vypnutí vyzerá všetko ako predtým (žiadne nové farby, odznaky, žiara ani animácie).",
      "Herná identita: Pokémon = žltá #ffcb05 + modrá #38bdf8, MTG = zlatá #c9a227 + teal #2dd4bf; odznak hry je vždy ikona + text + farba. Zmiešaný balík má dvojfarebný MIX odznak a pásik.",
      "Efekty v zoznamoch a hlavičkách: balíky a decky v pickeri dostali herný rám, pásik, vodoznak a jemný prelet svetla; hlavička pickera a súhrn decku majú farebnú auru podľa hry; karty v decku farebnú cenu a odznak roly.",
      "Animácie v deck summary: pomalé načítanie stĺpcov/štatistík a jemný shimmer; rešpektuje prefers-reduced-motion a pauzuje sa, keď je appka na pozadí.",
      "Farebný skener: skenovací rám a lúč v kamere sa farbia podľa zvolenej hry (žlto-modrý pre Pokémona, zlato-teal pre MTG); vypnutím „Efektov hier“ sa vráti pôvodný výzor skenera podľa témy.",
      "Pokémon deck builder (Casual 60): nový návrhár Pokémon balíkov z celej zbierky — štýly Auto / Rýchly / Evolučný / Control / Typ, mono-typový výber typu, zdieľaný limit ceny karty, virtuálne základné energie (dajú sa vypnúť) a bez sideboardu.",
      "Pravidlá Pokémon decku: 60 kariet, max. 4 kópie karty podľa názvu naprieč jazykmi a edíciami (viacjazyčné kópie sa zlúčia), aspoň 1 Základný Pokémon, evolučné línie sa dopĺňajú s predchádzajúcimi stupňami; základné energie bez limitu. Pri chýbajúcich pravidlách kariet ich appka dávkovo doplní z TCGdexu cez bridge.",
      "Správa Pokémon deckov: deck sa uloží s hrou, štýlom a typmi, zobrazí sa v spoločnom pickeri vedľa MTG deckov, s typovými odznakmi, grafom typov, rolami, detailom karty s úpravou počtu kópií a zmazaním/duplikovaním.",
      "Testy: 113 Flutter testov, 47/47 nových Pokémon deck browser testov (generovanie všetkých štýlov, jazykové kópie, limit ceny, virtuálne energie, UI, picker, detail, rehydratácia, herné efekty), 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský, 52/52 MTG deck builder, 13/13 grading ceny; flutter analyze bez chýb/varovaní (42 pôvodných info lintov)."
    ]
  },
  {
    "version": "0.9.2",
    "date": "2026-12-26",
    "changes": [
      "Kórejské karty sa už nezobrazujú ako anglické: príčinou bol zápis set kódu a čísla na spodku kórejskej karty. OCR ho často prečíta zle alebo zlepí s číslom (5y6a003/064c, 5y6a051/064c, svba, alebo úplne chýba a ostane len 059/064U), takže priame hľadanie podľa set kódu zlyhalo a vizuálny fallback vrátil anglickú kartu.",
      "Oprava OCR čísla: parser teraz rozpozná číslo zlepené so set kódom (5y6a003/064c → 003/064, SV6a003/064C → 003/064), vrátane riadkov v hlavnom OCR aj v páse na spodku karty.",
      "Záložné hľadanie podľa kórejského názvu: ak priame hľadanie podľa set kódu zlyhá, KoreanCardService vyhľadá kartu na oficiálnom kórejskom portáli podľa kórejského názvu, z obrázka vytiahne set + číslo, overí zhodu čísla (a vyberie najbližší set podľa fuzzy zhody) a kartu načíta z PTCG-database. Funguje aj keď OCR set kód vôbec neprečíta. Výsledky sa cacheujú.",
      "Kórejský rescue má prioritu pred čínskym v scan pipeline (rýchlejšie pre kórejské karty) a live-scan rescue dostáva číslo aj z live hintu.",
      "Overené naživo na všetkých štyroch reálnych kórejských vzorkách z fotiek: 나몰빼미 003/064 (set 5Y6A), 도희의 비기 059/064 (bez set kódu), 시드라 011/064 (set SVBA), 트리미앙 051/064 (set 5Y6A) — všetky sa našli ako kórejské (language: ko, zdroj ptcg-kr).",
      "Testy: 113 Flutter testov (nové testy na zlepené čísla, parsovanie oficiálneho search API a fallback podľa názvu+čísla), browser testy 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský, deck builder 52/52, grading ceny 13/13; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.9.1",
    "date": "2026-12-26",
    "changes": [
      "Cenovka karty s overeným gradingom: surová cena je hlavná (zelená) a cena overeného gradingu je v samostatnom ľalovom štítku na druhom riadku pod ňou (G 393,72 €). Ceny sa už nezalamujú cez viac riadkov a stupeň G 7,6 ostáva v odznaku na obrázku.",
      "Veľké sumy: do 100 000 € presná cena s nezlomiteľnými medzerami (99 999,99 €), od 100 000 € kompaktný zápis (123 tis. €), od 1 000 000 € (1,23 mil. €). Presná suma je vždy v tooltipe a v detaile karty; dlhšie hodnoty automaticky mierne zmenšia písmo.",
      "Zarovnané spodné gradienty: karty v jednom rade sú rovnako vysoké a .card-info sa roztiahne po celú zostávajúcu výšku karty, takže tmavé gradientové podfarbenie na spodku je pri susedných kartách zarovnané (aj keď má jedna z nich gradingový riadok navyše). Surové ceny sú na rovnakej linke.",
      "Testy: 108 Flutter testov, nový grading-price browser test 13/13 (zarovnanie výšok, gradientov, veľké sumy, kompaktný zápis), deck builder 52/52, ostatné browser testy 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.9.0",
    "date": "2026-12-26",
    "changes": [
      "Zarovnanie deck toolbaru: tlačidlo + Zostaviť deck už nie je posunuté nižšie — všetky tri prvky (výber decku, Zostaviť deck, ⋯) majú rovnakú výšku 40 px a sú vertikálne zarovnané.",
      "Farebné označenie: B je všade čierne s bielym písmenom (aj v označení farieb decku v hlavičke/súhrne a v zozname deckov), nie fialové. Výber farieb v sprievodcovi zobrazuje iba farebné kruhy so skratkami W / U / B / R / G (bez textových názvov farieb); čierna B je čierna s bielym B.",
      "Zoznam deckov v menu: karta decku je prekopaná podľa vzoru balíkov — jeden riadok s názvom a ceruzkou, počet kariet + odznak „Aktuálny“, štítky formátu/archetypu/farieb, vizuálna kôpka kariet z decku (skutočné obrázky kariet, prípadne náhradné placeholdery) a iba jedna cena dole. Odstránená duplicitná cena a rozhádzané zalomenie.",
      "Virtuálna karta: z obrázka aj textu virtuálnej základnej krajiny zmizli surové MTG kódy (({T}: Add {R}.)); karta má čistý generovaný vizuál a v detaile/popise slovenské označenie „Virtuálna základná krajina“.",
      "Testy: 108 Flutter testov, deck builder browser test 52/52, ostatné browser testy 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.26",
    "date": "2026-12-26",
    "changes": [
      "Oprava pochopenia menu Balíky: zobrazenie hlavičky je vrátené z verzie 0.8.24 — dvojriadková hlavička s výberom balíka/decku (ikona, názov, šípka), celkovou hodnotou a akciami hore; ostatné časti obrazovky zostali nezmenené.",
      "Riadok Zbierka | Decky na hranie je presunutý z hlavnej obrazovky do menu, ktoré sa otvorí kliknutím na Balíky (alebo na výber balíka/decku v hlavičke). V menu sa prepína medzi zoznamom balíkov a zoznamom deckov, zobrazuje aktuálny balík/deck a tlačidlo podľa zvoleného typu (Vytvoriť nový balík / Zostaviť nový deck); výber položky prepne zobrazenie a zatvorí menu.",
      "Zmeny z 0.8.25 (plná šírka deck panelu, farebné možnosti farieb, limit ceny karty v sprievodcovi decku) zostávajú zachované.",
      "Testy: 108 Flutter testov, deck builder browser test 45/45, ostatné browser testy 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.25",
    "date": "2026-12-26",
    "changes": [
      "Deck builder doladenie: panel decku a prepínač Zbierka / Decky na hranie sú teraz na plnú šírku kariet (rovnaké zarovnanie ako mriežka kariet).",
      "Výber balíka/decku: veľký výberový panel zmizol z hlavičky; hlavička je kompaktná v jednom riadku (logo, hodnota, akcie). Aktuálny balík alebo deck sa vyberá v menu, ktoré sa otvorí po kliknutí na Balíky v spodnej navigácii — menu ukazuje aktuálny balík/deck a zoznam na prepnutie.",
      "Výber farieb: farebné možnosti sú teraz farebne odlíšené (Biela W, Modrá U, Čierna B, Červená R, Zelená G) s názvom farby a zaškrtnutím; Auto ostáva neutrálne.",
      "Limit ceny karty: presunutý z Nastavení priamo do sprievodcu zostavovaním decku („Limit ceny karty“). Predvolene bez limitu (prázdne alebo 0); hodnota sa naďalej ukladá do nastavení, takže ostáva zachovaná pri ďalšom otvorení a v zálohách.",
      "Testy: 108 Flutter testov, deck builder browser test 44/44, ostatné browser testy 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.24",
    "date": "2026-12-26",
    "changes": [
      "MTG deck builder: pribudla sekcia Decky na hranie (prepínač Zbierka / Decky na hranie). Automaticky zostaví hrateľný MTG deck zo všetkých naskenovaných MTG kariet naprieč balíkmi. Formáty: Casual 60 (max. 4 kópie, 24 landov, 15-kartový sideboard) a Commander 100 (singleton, 37 landov, legendárny commander podľa color identity).",
      "Sprievodca deckom: formát, štýl (Aggro / Midrange / Control / Ramp / auto), farby (auto alebo vybrané max. 3), doplnenie virtuálnych základných landov a sideboard. Algoritmus volí farby a archetyp podľa zbierky, rozdeľuje roly (removal, wipe, counter, draw, ramp, finisher, creatury), stavia mana curve, dodržiava limity kópií, skladá landy podľa farebných pipov a navrhne sideboard. Pri každej karte ukáže rolu a dôvod zaradenia; upozorní na chýbajúce karty, landy alebo limit ceny.",
      "Virtuálne základné landy: chýbajúce Plains / Island / Swamp / Mountain / Forest sa doplnia ako virtuálne — v mriežke majú fialový odznak Virtuálna, šikmý rám a vlastný obrázok, v detaile sú označené ako „Virtuálna karta — fyzicky ju nevlastníš“ a nerátajú sa do hodnoty decku.",
      "Nastavenia: pribudol Limit ceny karty v decku (predvolene bez limitu). Karty drahšie ako limit sa pri navrhovaní decku vynechajú; limit sa dá kedykoľvek zmeniť v Nastaveniach.",
      "Decky: deck sa uloží do samostatnej kolekcie (záloha/obnova ho zachová), dá sa premenovať, duplikovať, zmazať, upraviť počet kusov alebo odstrániť kartu; karty v zbierke zostávajú nedotknuté. Staršie MTG karty si appka pri prvom stavaní decku dávkovo doplní chýbajúce Scryfall údaje (mana value, legalities, oracle id) a uloží ich.",
      "Testy: 108 Flutter testov, browser testy 53/53 E2E, 13/13 layout, 42/42 výbery, 20/20 XSS, 9/9 čínsky, 10/10 kórejský a 37/37 deck builder; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.23",
    "date": "2026-12-26",
    "changes": [
      "Kórejské karty (Hangul): pridaný kórejský ML Kit OCR model a kórejský katalóg (PTCG-database). Kórejské karty sa už neukladajú ako anglické — výsledná karta má kórejský názov, edíciu, číslo, pravidlá, kórejský obrázok, jazyk ko a vlajku 🇰🇷. Ak latinský OCR prečíta kórejský názov ako šum, pred vizuálnym fallbackom sa spustí kórejský OCR a karta sa vyhľadá podľa vytlačeného set kódu a čísla (SV6a, 003/064).",
      "Parser a porovnávanie názvov rozumejú Hangulu (kórejské názvy, štítky kariet aj kórejské set kódy); kórejské karty nemajú TCGdex/PriceCharting cenové požiadavky.",
      "Ceny po naskenovaní: TCGdex presunul ceny do hlavného objektu pricing (jednotlivé varianty už pricing nemajú), preto sa po pridaní karty zobrazovalo 0,00 €. Cena sa teraz načíta hneď z hlavného pricing vrátane variantov a histórie; manuálna aktualizácia cien má throttle a retry/backoff pri 429, takže väčší balík už nezostáva bez cien.",
      "Testy: 107 Flutter testov (kórejský katalóg, parser, mapovanie karty, ceny TCGdex), kórejský browser UI test 10/10, flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.22",
    "date": "2026-12-26",
    "changes": [
      "Čínske karty sa už neukladajú ako anglické: ak latinský OCR model prečíta čínsky názov ako latinský šum (Fes, AEA, …) a karta by sa inak našla iba vizuálne ako anglická, Raritio pred vizuálnym fallbackom spustí čínsky OCR a vyhľadá kartu v čínskom katalógu. Výsledná karta má čínsky názov, edíciu, číslo, pravidlá, čínsky obrázok a jazyk zh-cn (čínska vlajka).",
      "Pridaná čínska OCR rescue cesta v OCRService/BridgeService; upravené testy a overené na čínskych vzoroch."
    ]
  },
  {
    "version": "0.8.21",
    "date": "2026-12-26",
    "changes": [
      "Zjednotený riadiaci riadok balíka: vyhľadávanie, radenie, filter (a tlačidlo Presúvať) sú v jednom kompaktnom riadku; počet kariet a tlačidlo Vymazať filtre sú v paneli filtra. Pri balíku s menej ako 5 kartami sa tento riadok skryje, aby nový malý balík zostal čistý.",
      "AI grading: fotoaparát v grading režime používa maximálne rozlíšenie a kontrola „fotka je príliš malá“ akceptuje už bežnú 720×1280 fotku (minimálna krátka strana 640 px namiesto 900 px). Karta správne v rámiku sa už neoznačuje ako malá.",
      "Čínske karty (zjednodušená čínština): OCR už nepreskočí čínsky/japonský model po šumovom latinskom výsledku, parser rozpozná čínske set kódy ako CSV8C, CSV9.5C či SV5C, a pridaný je čínsky katalóg (PTCG-CHS-Datasets) s lokálnym cacheovaním pre edície, ktoré TCGdex nemá. Hľadá podľa čínskeho názvu, čísla karty a set kódu; zobrazí pravidlá, útoky aj obrázok a nerobí zbytočné cenové požiadavky.",
      "Testy: 93 Flutter testov, 53/53 E2E, 13/13 layout, 42/42 výberové panely, 20/20 XSS skenov a JS testy prechádzajú; flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.20",
    "date": "2026-12-26",
    "changes": [
      "Bezpečnosť (vysoká): opravené XSS v HTML výstupoch a inline onclick/onchange handleroch (názvy, ID, edície, pravidlá kariet, grading, onboarding, zdieľané balíky). Škodlivé dáta z importovanej zálohy už nemôžu spustiť JavaScript vo WebView s prístupom k flutterBridge; všetky dynamické hodnoty v handleroch escapuje jsString a CSS trieda pre finish je sanitizovaná.",
      "Bezpečnosť: hlavná WebView už nenaviguje na nič okrem zabudovanej stránky Raritio (a about:blank); http/https odkazy sa otvárajú v izolovanom prehliadači a ostatné schémy (file:, content:, intent:, javascript:, data:) sú blokované. CSP má connect-src 'self'.",
      "Bezpečnosť aktualizácií: latest.json sa prijme len s HTTPS GitHub release URL, správnym formátom verzie a SHA-256; sťahovanie má limit 300 MB a pred kontrolou podpisu sa overí presná veľkosť.",
      "Bezpečnosť záloh: automatické denné zálohy už neobsahujú Supabase session tokeny (manuálne zálohy ich naďalej nesú kvôli obnove účtu na novom zariadení).",
      "Bezpečnosť deep linkov: raritio://friend/… a raritio://share/… vyžadujú potvrdenie používateľa pred pridaním kamoša alebo zdieľaného balíka.",
      "Android: usesCleartextTraffic=false, READ_EXTERNAL_STORAGE už len do API 32, sanitizácia názvu záložného súboru.",
      "Výkon: vyhľadávanie v balíku je pri rýchlom písaní debouncované (120 ms), takže veľký balík sa neprekresľuje pri každom znaku; požiadavky na TCGdex a Scryfall sú serializované cez RequestThrottle, takže súbežné načítanie setov už nespôsobuje dávkové bursty a rate-limit 429.",
      "Overené: 53/53 browser E2E testov, 20/20 XSS skenov, 78 Flutter testov, JS testy a flutter analyze bez chýb/varovaní."
    ]
  },
  {
    "version": "0.8.19",
    "date": "2026-12-26",
    "changes": [
      "Výberové polia (<select>) už nepoužívajú natívny biely Android dropdown: všetky sú nahradené vlastným panelom podľa aktívnej témy (Glass, Poke, Magic, Stone, Klasika) s rovnakými farbami, priehľadnosťou, rádio indikátorom a zaoblenými možnosťami. Platí to pre filter balíka (hra, farba/typ/kategória, edícia, rarita, prevedenie, jazyk) aj pre presun/kopírovanie kariet (hra, farba/typ/kategória, edícia, cieľový balík).",
      "Zachované je správanie pôvodných selectov: onchange sa spustí po výbere, hodnoty sa čítajú rovnako, výber sa zavrie cez Escape, tlačidlo Zavrieť, klik mimo panel alebo Android späť a klik na label pole otvorí výber.",
      "Overené: real-browser interakčné testy výberových panelov (42/42), 68 Flutter testov a JS testy prechádzajú."
    ]
  },
  {
    "version": "0.8.18",
    "date": "2026-12-26",
    "changes": [
      "Opravené vyhľadávacie pole v balíku v Glass téme (už nie je čierne, má priesvitný glass vzhľad) a vo všetkých témach má rovnakú výšku ako ovládanie zoradenia (#binder-sort-button).",
      "Do balíka pribudol filter: tlačidlo Filter otvorí panel s výberom hry, farby/typu/kategórie, edície (setu), rarity, prevedenia a jazyka; kombinuje sa s textovým vyhľadávaním a zobrazuje počet zobrazených kariet aj počet aktívnych filtrov.",
      "V presune/kopírovaní kariet sa výber farby/typu/kategórie a edície prispôsobuje zvolenej hre: MTG zobrazí len MTG možnosti a MTG edície, Pokémon len Pokémon možnosti a Pokémon edície. Zmena hry vyčistí neplatné voľby.",
      "Všetky <select> prvky v appke (presun/kopírovanie aj filter balíka) sú štýlované podľa aktívnej témy vrátane Glass (vlastná šípka, pozadie, okraj a focus).",
      "MTG edície sa v ponuke edícií zobrazujú s názvom a kódom (napr. Foundations (FDN)); staršie MTG karty s chýbajúcim názvom edície dostanú názov z kódu a po otvorení Popisu karty sa doplnia aj chýbajúce údaje o edícii.",
      "Overené: flutter analyze bez chýb/varovaní, 68 Flutter testov a JS testy (vrátane nových testov filtra a závislosti výberov od hry) prechádzajú."
    ]
  },
  {
    "version": "0.8.17",
    "date": "2026-12-25",
    "changes": [
      "Rýchlejšie otváranie veľkých balíkov: karty v mriežke používajú menšie thumbnail obrázky (TCGdex low.webp, Scryfall normal, Pokémon TCG .png) a skutočné lazy načítanie cez IntersectionObserver (načítajú sa len viditeľné karty + okraj 500 px). Detail karty naďalej používa plnú kvalitu.",
      "Do balíka pribudol filter/vyhľadávanie: hľadá v názve, edícii, čísle, autorovi, type line, oracle/efekte, kľúčových slovách, farbách, schopnostiach a útokoch (bez ohľadu na diakritiku, viac slov = AND). Zobrazuje počet zobrazených kariet a tlačidlo Vymazať.",
      "V akciách balíka pribudlo Presunúť / skopírovať karty…: vyberie karty podľa hry, MTG farby alebo typu (Land, Creature, Instant…), Pokémon kategórie (Pokémon/Trainer/Energy), Trainer typu (Item/Supporter/Stadium/Tool), Pokémon typu, edície a textu; potom ich presunie alebo skopíruje do zvoleného balíka (počty kusov sa správne zlúčia).",
      "MTG karty si ukladajú farby (colors/colorIdentity) kvôli filtrovaniu; staršie karty ich doplnia po otvorení Popisu karty.",
      "68 Flutter testov a JS testy prechádzajú."
    ]
  },
  {
    "version": "0.8.16",
    "date": "2026-12-25",
    "changes": [
      "Znížené riziko IP blokovania zo Scryfallu: automatická aktualizácia cien po štarte už znovu nesťahuje ceny kariet, ktoré boli aktualizované v posledných 6 hodinách (ručná aktualizácia ich stále obnoví). Ceny MTG sú cacheované podľa presného Scryfall ID + finishu (6 h), Scryfall price požiadavky sú throttlované (200 ms), rešpektujú Retry-After a majú timeout; fronta cien je mierne spomalená (180 ms).",
      "Opravená URL pre presnú cenu MTG printu (/cards/{id}, predtým omylom /cards/cards/{id}, čo padalo na fuzzy cenu podľa mena).",
      "Overené: sumár ceny balíka (binderTotalValue, hlavička balíka, prehľad aj zdieľanie) počíta cena × počet kusov pre každú kartu, takže viac kópií sa násobí správne.",
      "68 Flutter testov a JS testy prechádzajú."
    ]
  },
  {
    "version": "0.8.15",
    "date": "2026-12-25",
    "changes": [
      "Ochrana proti rate-limitu a zaseknutej sieti pri hľadaní kariet (najmä MTG / Scryfall): katalógové GET odpovede sa 10 minút cacheujú, požiadavky sú jemne rozložené (Scryfall ~130 ms, TCGdex ~60 ms), rešpektuje sa Retry-After pri 429 a po 429/network chybe sa už neskúšajú ďalšie varianty dopytu (predtým to mohlo točiť ~15 s). Po krátkom backoffe ďalšie skenovanie znovu prejde.",
      "HTTP timeout skrátený na 4 s, max. 3 pokusy; backoff sa drží per-host a neblokuje druhý katalóg.",
      "68 Flutter testov a JS testy prechádzajú."
    ]
  },
  {
    "version": "0.8.14",
    "date": "2026-12-25",
    "changes": [
      "Po väčšom počte skenovaní (napr. ~26 kariet) sa mohol ML Kit OCR recognizer zaseknúť a čakať na 15-sekundovom timeoute, takže ďalšie skenovanie pôsobilo ako 15 s „točenie“. Timeout je teraz 5–6 s, po timeoute/chybe sa recognizer zatvorí a vytvorí nanovo a pokus sa zopakuje; ďalšie skenovanie je znovu rýchle.",
      "HTTP požiadavky na katalóg majú 6 s timeout s retry, aby zaseknutá sieť neblokovala hľadanie karty.",
      "Po skenovaní sa už nemažú len dočasné fotky, ale aj pomocné .crop.jpg / .strip.jpg / .gray.jpg súbory, takže sa počas dlhej session nehromadia.",
      "Pridané testy/overenie (68 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.13",
    "date": "2026-12-25",
    "changes": [
      "Live automatické skenovanie už nečaká na čitateľný názov: ak detektor karty vidí kartu v rámiku niekoľko snímok po sebe (aj keď OCR číta len „Ancient“ alebo nič), automaticky spraví kvalitnú still snímku a spustí plný OCR pipeline. Rovnaké hlasovanie názvov ostáva pre rýchle zachytenie, keď je názov čitateľný.",
      "Ešte robustnejšie čítanie spodnej lišty: pridaný záložný vysokorozlišovací OCR výrez spodnej časti karty (2200 px, spodných ~14 %) pri každej karte, kde bežný pásik nenašiel číslo alebo kód setu; live pásik je užší (0,86–0,995) a 1600 px.",
      "Parser zvládne OCR rozseknutý kód setu (SV E EN 010 → SVE 010), zámenu EM/EW/EH/FN za EN v kóde setu (SVEEM 010 → SVE 010) a pri páde set cache skúsi priamy TCGdex set id (SVE → sve).",
      "Obalové odznaky (Ancient!, Ancient™, Future, Paradox, VSTAR…) sa ignorujú aj s interpunkciou; z názvu sa odstráni prilepený odznak (Scream Tail Ancient → Scream Tail).",
      "Pridané testy na tieto OCR tvary (68 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.12",
    "date": "2026-12-25",
    "changes": [
      "Automatické live rozpoznávanie je odolnejšie voči blikajúcemu OCR: namiesto dvoch striktne po sebe idúcich rovnakých snímok sa hlasuje nad poslednými ~3 sekundami. Dva zhodné názvy (aj keď sa číslo medzitým neprečíta alebo zmení) už spustia zachytenie; ak bolo v niektorom čítaní číslo, použije sa.",
      "Parser už neberie označenia v obrázku ako názov karty (Ancient, Future, Paradox, Single Strike, Rapid Strike, Fusion Strike, Radiant, VSTAR, VMAX, Rule Box a pod.). parsePlainText už nevráti samotný junk text, takže live skener nehľadá napr. „Ancient“ namiesto „Scream Tail“.",
      "Kliknutím na názov karty v jej detaile sa názov skopíruje do schránky (s krátkym potvrdením „Názov karty skopírovaný.“).",
      "Do testovacej sady pribudla fotka Scream Tail - 042-131 - Normal - 20261225_163417.jpg.",
      "Pridané testy na Ancient/Future badge a čistý parser (68 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.11",
    "date": "2026-12-25",
    "changes": [
      "Opravené hľadanie základných energií (Basic Fire Energy #010, Basic Fighting Energy #014, SVE): regex na číslo tvaru 123/456 omylom bral časť copyrightu Nintendo/Creatures ako endo/Creature, takže sa skutočné samostatné číslo SVE EN 010/014 vôbec nespracovalo. Pridané hranice tokenov a kontrola plausibility čísla; standalone parser zvládne aj OCR zámeny O10/J014.",
      "Do okna Popis karty pribudlo tlačidlo Preložiť do slovenčiny: text karty (MTG oracle/flavor text aj obe strany multi-face kariet, Pokémon efekty schopností/útokov/pravidlá) sa preloží strojovým prekladom a zobrazí v slovenčine; dá sa prepínať medzi prekladom a originálom.",
      "Do testovacej sady pribudli fotky Basic Fire Energy - 010 - Normal - 20261225_162518.jpg a Basic Fighting Energy - 014 - Normal - 20261225_162514.jpg.",
      "Pridané testy na ochranu proti falošnému / číslu z copyrightu a OCR tvary čísel (66 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.10",
    "date": "2026-12-25",
    "changes": [
      "V detaile karty pribudlo tlačidlo Popis karty (aj v náhľade výsledku hľadania): zobrazí text karty a vysvetlenie mechaník.",
      "MTG: typ karty, mana cost, oracle text, flavor text, sila/odolnosť, obe strany multi-face kariet (adventure, split a pod.) a slovenské vysvetlivky ku kľúčovým slovám a mechanikám (Deathtouch, Flying, Trample, Kicker, Saga, Treasure, Ward, Scry, Mill a ďalšie).",
      "Pokémon: schopnosti, útoky, pravidlá, efekt trénera/energie, text karty a základné vysvetlivky (ex, V, VMAX, VSTAR, Tera, Rule Box, Prize card a pod.).",
      "Staršie uložené karty bez textu si po kliknutí dotiahnu popis zo Scryfallu / TCGdexu a uložia si ho.",
      "Pridané testy/overenie pre pravidlá kariet (66 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.9",
    "date": "2026-12-25",
    "changes": [
      "Opravená kontrola aktualizácií: appBuildNumber sa už aktualizuje spolu s verziou (predtým zostal na 700, takže appka ponúkala „novú“ verziu aj keď bola aktuálna). Pri rovnakej/novejšej nainštalovanej verzii sa zobrazí „Máš aktuálnu verziu 0.8.9.“",
      "Automatická aktualizácia cien po štarte už neotravuje chybovou hláškou, keď jedna karta nemá cenu. Pri ručnej aktualizácii cien sa pri zlyhaní zobrazí nepriehľadná čitateľná hláška, po kliknutí otvorí zoznam kariet, ktoré sa nepodarilo aktualizovať; kliknutím na kartu sa otvorí jej detail.",
      "Pridané testy/overenie JS logiky (66 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.8",
    "date": "2026-12-25",
    "changes": [
      "Rýchlejšie čítanie čísla karty dole pri živom skenovaní: spodný OCR pásik je užší (spodných ~15 % karty namiesto 24 %), zmenšený na 1400 px a názov aj číslo sa čítajú súbežne s dvoma samostatnými ML Kit recognizermi namiesto sériového čakania. Rovnaký užší pásik sa používa aj pri still fotke.",
      "Pri rozpoznanej karte v skeneri pribudol priamo vedľa tlačidla stepper počtu kusov (1–99) — kartu možno pridať rovno viac krát bez opakovaného skenovania. Potvrdenie zobrazí počet kusov a do balíka sa pripočíta zvolený počet.",
      "Pridané testy/overenie pre nový live strip a JS logiku pridávania kariet (66 Flutter testov, JS testy prechádzajú)."
    ]
  },
  {
    "version": "0.8.7",
    "date": "2026-12-25",
    "changes": [
      "Oprava Forest #193 (HOB): doplnená záložná rekonštrukcia čísla/setu z celého OCR textu karty, keď samostatný spodný pásik neprečíta drobný modrý text; testovacia sada obsahuje novú fotku Forest - 193 - Normal - 20261225_144254.jpg.",
      "Skener si pamätá poslednú zvolenú hru (Pokémon / MTG) – po výbere MTG a zatvorení skenera už po znovuotvorení nepadá späť na Pokémon; voľba sa ukladá aj po reštarte appky.",
      "Rýchlejšie skenovanie:",
      "detekcia karty už bežne nepočíta tretí (kamerový) prior, použije ho len ako záložný;",
      "rotácia výrezu pri OCR sa skúša len vtedy, keď prvý prechod neprečíta takmer žiadny text (nie pri každej chýbajúcej číslici);",
      "po automatickom odfotení sa najprv využije live OCR nález; slabý MTG nález bez čísla už neukáže iné karty, ale prepustí plné OCR;",
      "Pokémon a MTG sa hľadajú paralelne; pri MTG sa po presnom zásahu set + number preskočí zbytočný široký dopyt podľa mena;",
      "rýchlejší homografický warp karty (priamy pixel buffer namiesto setPixelRgb) a cache temp súborov pre live skenovanie;",
      "vizuálne DINOv2 porovnanie sa preskočí, keď presná dvojica set + číslo už sedí (napr. energie).",
      "Pridané testy na Forest spodnú lištu a ďalšie MTG OCR tvary (66 testov)."
    ]
  },
  {
    "version": "0.8.6",
    "date": "2026-12-25",
    "changes": [
      "Detekcia kariet z blízka (MTG sagy, full-art a iné karty vyplňajúce takmer celú fotku): appka už nezachytí vnútorný potlačený rám karty namiesto vonkajšieho okraja. Skúša viac odhadov veľkosti karty (bežný rámik, rámik kamery a prior pre veľkú kartu) a vyberie najlepšie podloženú vonkajšiu hranicu, takže spodná čierna lišta s číslom karty a kódom setu zostane v orezaní.",
      "Opravené čítanie názvov s 5 a viac slovami (Burn, Burn, Tree and Fern) a názvov s výkričníkom (The Eagles Are Coming!), ktoré parser predtým odmietal ako text pravidiel.",
      "Číslo karty sa už neberie z pravidiel v strede karty (napr. 6/6 z „a 6/6 red Dragon token“) – hľadá sa iba v spodnej časti karty.",
      "MTG parser zvládne OCR tvary HOB★EN, HOBEN, U0990, 10090, P0321 Bundle; dopyt sa čistí od zvyškov typu 6/6. Pri sage The Misty Mountains Cold #321 sa teraz presne vyberie Bundle print a pri Burn, Burn, Tree and Fern #90 správny HOB print namiesto iných kariet. Rovnaké parsovanie čísla/setu sa používa aj pri živom skenovaní (automatické zachytenie).",
      "Pridané testy na detekciu vonkajšieho okraja pri blízkej fotke, 5-slovné názvy, 6/6 v pravidlách a MTG spodnú lištu (66 testov)."
    ]
  },
  {
    "version": "0.8.5",
    "date": "2026-12-25",
    "changes": [
      "Opravené hľadanie kariet s číslom bez „/total“ (Basic Energy, základné energie, špeciálne sety, MTG): spodná lišta sa parsuje aj na samostatné číslo a kód setu vrátane OCR zlepených tvarov (napr. MEE EN 014, SVEEN014, SV7a 014, L 0314 HOB EN, H 0014). Číslo sa pridá do dopytu, takže karta sa nájde aj vtedy, keď sa jej vytlačený názov líši od katalógového (Basic Energy / Basic Fighting Energy vs Fighting Energy).",
      "Fotky z galérie v landscape režime a karty natočené nabok/naopak: fotka sa pred detekciou otočí do portrait tvaru, karta sa vyrovná a ak prvý OCR prechod nevidí číslo alebo názov, skúšajú sa aj otočené varianty výrezu (180°, 90°, 270°). Opravuje prípad Basic Fighting Energy #014 (SVE), ktorý sa v landscape fotke predtým orezal len na stredný symbol energie.",
      "OCR zlepšenia: rozdeľovanie zlepených slov (BasicEnergy → Basic Energy), variant dopytu bez „Basic“ prefixu pre energie a presné hľadanie podľa kódu setu + čísla karty, keď sa vytlačený názov líši od katalógového (SVE 014 → sve-014).",
      "Ak TCGdex nemá pre kartu obrázok (napr. sada SVE), appka ho doťahuje z Pokémon TCG API CDN (images.pokemontcg.io).",
      "MTG: Scryfall sa pýta na všetky printy a extra karty (unique=prints&include_extras=true) a presný print sa pinuje podľa set: + number: z OCR. Pribudlo rozpoznanie liečby Full Art, Borderless, Bundle, Token/Helper, Showcase, Extended Art a Adventure – zobrazuje sa v podtitule a full-art karty sa už nájdu ako samostatná možnosť (napr. Plains #314 / #194, Island #190, Bundle #321, token Enduring Story). Pri 429 od Scryfallu sa dopyt automaticky zopakuje.",
      "MTG cena sa doťahuje podľa presného Scryfall ID printu a finishu (normal / foil / etched), nie podľa fuzzy mena.",
      "Testovacia sada: Plains #194 je nonfoil Full Art; pridaná fotka Basic Fighting Energy - 014 - Normal - 20261225_122406.jpg.",
      "Pridané testy na standalone/zlépené čísla, landscape rotáciu karty, MTG collector info a Basic Energy query varianty (63 testov)."
    ]
  },
  {
    "version": "0.8.4",
    "date": "2026-12-25",
    "changes": [
      "Detekcia karty na fotkách z galérie / inej kamery: hľadanie sa prispôsobí fotkám, kde karta vypĺňa väčšiu časť záberu (cca 78 % šírky), so záložným pôvodným rámikom, ak prvý odhad neuspeje.",
      "Na 27 testovacích fotkách (rôzne uhly, odlesky, holo/reverse vzory, čínske karty) sa karta našla a perspektívne vyrovnala 27/27; opravené boli prípady, kde sa predtým orezal vnútorný obrázok namiesto celej karty alebo sa karta nenašla.",
      "Vizuálne porovnanie DINOv2 na vyrovnaných kartách našlo správny print v top-1 alebo top-3 u väčšiny testovacej sady; pri rovnakom umení viacerých setov rozhoduje číslo karty z OCR."
    ]
  },
  {
    "version": "0.8.3",
    "date": "2026-12-25",
    "changes": [
      "Perspektívna korekcia karty: appka pred OCR aj vizuálnym porovnaním nájde okraje karty (detekcia farebných hrán v okolí rámika), vypočíta rohy a kartu vyrovná homografiou na čistý obdĺžnik 2,5 : 3,5 bez stola a skosenia.",
      "Detekcia používa farebné hrany (RGB), takže nájde kartu aj keď má podobnú svetlosť ako stôl; pri neistej detekcii padá späť na pôvodný orez rámika / 95 % šírky.",
      "Live skenovanie spracúva celý farebný NV21 obraz (nielen jas), takže warp, OCR pásy aj DINOv2 dostanú skutočnú farbu karty. Vizuálne porovnanie tak sedí s farebným indexom.",
      "Názov, číslo a kód setu sa po vyrovnaní čítajú z tesných pásov karty, čo stabilizuje OCR pri natočení, odlesku aj menšej karte v rámiku.",
      "Pridané testy detekcie rohov a perspektívneho warpu (58 testov)."
    ]
  },
  {
    "version": "0.8.2",
    "date": "2026-12-25",
    "changes": [
      "Dlhé podržanie karty: výber s ikonou koša sa zruší kliknutím kamkoľvek mimo dlaždice danej karty. Klik na inú dlaždicu výber zruší bez otvorenia detailu.",
      "Ak je od karty iba 1 kus, kôš (aj tlačidlo v detaile) kartu zmaže okamžite bez otázky na počet. Pri viacerých kusoch sa zobrazí výber 1, 2, 3… alebo posuvník od 1 po maximum.",
      "Live skenovanie po stabilnom zachytení karty automaticky spraví kvalitnú snímku s autofocusom a expozíciou – rovnakú, ako pri stlačení spúšte – a rozpozná ju plným postupom. Stream snímka s živým čítaním zostáva ako záloha, keď sa snímka nezachytí.",
      "Oprava OCR názvov: zámena „ek“ namiesto „ex“ (napr. „Jolteon ek“) sa pri hľadaní automaticky skúša aj ako „Jolteon ex“.",
      "Vizuálne zhody sa pri neistom OCR zapájajú ochotnejšie (hranica podobnosti 0,66 namiesto 0,72), takže odlesky a špeciálne vzory častejšie prepnú na správny print."
    ]
  },
  {
    "version": "0.8.1",
    "date": "2026-12-25",
    "changes": [
      "Odoberanie kariet priamo zo zoznamu: dlhé podržanie dlaždice zobrazí v rohu ikonu koša. Dialóg ponúkne koľko kusov odobrať – tlačidlá 1, 2, 3 (pri viac kusoch podľa počtu), a ak je kariet viac ako 5, číselný posuvník od 1 po maximálny počet.",
      "Rovnaký dialóg na odobratie sa otvára aj z detailu karty (tlačidlo „Odstrániť z tohto balíka“).",
      "Live skenovanie je presnejšie a rýchlejšie: karta sa oreže presne podľa rámika na obrazovke, OCR číta iba zväčšený vrch karty (názov) a spodok (číslo + kód setu), nie celú kartu.",
      "Výsledok z živého čítania sa použije hneď na vyhľadanie bez druhého OCR prechodu; vizuálne overenie sa spustí iba pri neistej zhode. Pri nečitateľnom čísle stačí stabilný názov 3 snímky.",
      "Ak sa kód setu prečíta chybne, hľadanie skúsi kartu nájsť aj bez neho.",
      "Vizuálne porovnanie dostane presný orez karty (celú kartu bez okolia), čo zvyšuje presnosť pri odleskoch a špeciálnych vzoroch."
    ]
  },
  {
    "version": "0.8.0",
    "date": "2026-12-24",
    "changes": [
      "Skenovanie je bez spúšte: kartu stačí držať v rámiku a appka ju rozpozná sama. Dve zhodné čítania zamrznú snímku a otvoria návrh; spúšť zostáva ako poistka a na výber z galérie.",
      "Skenovanie je rýchlejšie a neseka: fotka sa dekóduje raz v izoláte, OCR číta iba pásy s názvom a spodnou lištou, vizuálne hľadanie beží na pozadí a pri silnom OCR sa už nespúšťa.",
      "Obrazovka skenera je zamknutá na výšku (portrét), otáčanie telefónu kartu nerozhodí.",
      "Rovnaká karta s rovnakým prevedením sa po ďalšom naskenovaní pripočíta ako ďalší kus (×2, ×3…). Počet kusov sa dá upraviť v detaile karty tlačidlami − a +.",
      "Karty rôznych prevedení sa ukladajú oddelene: Normal, Holo, Reverse Holo, Reverse Holo s Poké Ball / Master Ball, Etched a ďalšie špeciálne vzory. MTG karty majú samostatné prevedenia Normal / Foil / Etched s vlastnými cenami.",
      "Dočasné hlášky (ceny aktualizované, karta pridaná, skenujem…) boli zrušené. Chyby zostávajú na obrazovke, kým ich neklikneš."
    ]
  },
  {
    "version": "0.7.0",
    "date": "2026-12-24",
    "changes": [
      "Opravené skenovanie nových kariet: názov sa už nemýli s textom schopnosti (Tera pravidlo) — Jolteon ex z Prismatic Evolutions a ďalšie Tera ex karty sa rozpoznajú.",
      "Číslo karty a kód setu (napr. „PRE EN 030/131“) sa čítajú samostatným prechodom OCR na spodnej lište karty; presné porovnanie čísla odstránilo zámeny 030 vs 130.",
      "Hľadanie využíva kód setu (PRE → Prismatic Evolutions) a pri nečitateľnom čísle uprednostní najnovší print namiesto starého.",
      "Fotka sa orezáva na 95 % šírky; keď prvý odhad nemá číslo alebo názov, appka potichu odfotí až 2 ďalšie snímky a vyberie najlepšiu.",
      "Pribudlo vizuálne rozpoznávanie (DINOv2-small + index všetkých anglických kariet z TCGdexu): pri odleskoch, holo/reverse vzoroch alebo nečitateľnom texte nájde kartu podľa obrázka a pri úspešnom OCR potvrdí správny print.",
      "Vizuálny model a index (~33 MB) sa stiahnu raz na pozadí a uložia v appke."
    ]
  },
  {
    "version": "0.6.6",
    "date": "2026-12-13",
    "changes": [
      "Opravené nečitateľné štítky (rarita, počet kariet) v zdieľanom balíku pri svetlých témach (Glass, Poke, Magic, Stone)."
    ]
  },
  {
    "version": "0.6.5",
    "date": "2026-12-13",
    "changes": [
      "V konverzácii záujmu sa dá ťuknúť na kartu a otvorí sa jej detail.",
      "Z detailu karty vedie tlačidlo v hornej lište späť do konverzácie.",
      "Like v detaile karty má nový dizajn, zhodný so sekciou Záujem."
    ]
  },
  {
    "version": "0.6.4",
    "date": "2026-12-13",
    "changes": [
      "Lajk a Záujem pri kartách majú rovnaký dizajn; Záujem je väčší a výraznejší.",
      "Zvonček s upozorneniami pribudol do hlavičky appky, vidno ho aj mimo Zdieľaných.",
      "Počet neprečítaných upozornení sa zobrazuje priamo na zvončeku."
    ]
  },
  {
    "version": "0.6.3",
    "date": "2026-12-13",
    "changes": [
      "Aktualizácia už nezlyhá, keď Android medzitým zmaže súbor v cache.",
      "Pri zlyhaní aktualizácie pribudlo tlačidlo „Stiahnuť ručne“ s odkazom na GitHub."
    ]
  },
  {
    "version": "0.6.2",
    "date": "2026-12-13",
    "changes": [
      "Opravené Zdieľané: obrazovka ostala prázdna a záložky nereagovali.",
      "Výzva na doplnenie krajiny už netvrdí, že treba zapnúť objavenie."
    ]
  },
  {
    "version": "0.6.1",
    "date": "2026-12-13",
    "changes": [
      "Pribudlo označenie „Mám záujem“ pri kartách v zdieľanom balíku.",
      "Majiteľ balíka vidí, kto má o kartu záujem, a môže záujem prijať alebo odmietnuť.",
      "Ku každému záujmu patrí krátka textová konverzácia bez obrázkov a bez platieb.",
      "Pribudli upozornenia v appke: lajky, záujmy, nové správy a žiadosti o kamošstvo.",
      "Upozornenia sa načítajú po otvorení appky; Raritio nepoužíva push notifikácie.",
      "Pri otvorenej appke sa nová udalosť zobrazí ako banner a badge v Zdieľaných.",
      "Lajky na tú istú kartu sa v upozorneniach zlučujú do jednej správy.",
      "Opravené prepínanie záložky „Hráči“ v Zdieľaných; pribudli štyri záložky.",
      "Existujúcim používateľom bez krajiny sa v Zdieľaných zobrazí výzva na doplnenie profilu.",
      "Existujúci hráči sú po migrácii viditeľní a dajú sa vyhľadať; viditeľnosť sa dá vypnúť v profile.",
      "Existujúcim profilom bez krajiny migrácia doplní Slovensko (SK).",
      "Vyžaduje sa SQL migrácia 2026-12-13_interest_notifications.sql."
    ]
  },
  {
    "version": "0.6.0",
    "date": "2026-12-13",
    "changes": [
      "Pribudol prvotný sprievodca nastavením: profil, krajina, objavenie, výber témy a vytvorenie prvého balíka.",
      "Predvolená téma pre nových používateľov je Glass; v ponuke je aj Stone.",
      "Po dokončení sprievodcu sa otvorí vytvorenie prvého balíka.",
      "Zdieľané obsahuje vyhľadávanie hráčov podľa prezývky alebo friend kódu.",
      "Odporúčania najprv ponúknu hráčov z rovnakej krajiny; chýbajúcich doplní z ostatných krajín.",
      "Pribudli friend requesty, prijímanie/odmietanie žiadostí a blokovanie hráčov.",
      "Existujúce profily sú predvolene skryté z odporúčaní, kým si objavenie nezapnú.",
      "Vyžaduje sa SQL migrácia 2026-12-13_player_discovery.sql."
    ]
  },
  {
    "version": "0.5.7",
    "date": "2026-11-05",
    "changes": [
      "Opravená cena holo kariet z TCGdex/Cardmarket, ktoré majú zároveň reverse-holo variant. Gengar 11/110 z Legendary Collection už neukazuje reverse-holo cenu 3 809,80 €, ale holo cenu približne 212,50 €.",
      "Cena gradingu sa naďalej vyberá podľa výslednej známky, nie podľa PSA 10."
    ]
  },
  {
    "version": "0.5.6",
    "date": "2026-11-05",
    "changes": [
      "Opravená cena gradingu: PriceCharting používa Grade 7/8/9/9.5, nie všetko PSA 10. Pri známke 7,6 sa teraz použije cena Grade 7.",
      "Automatické aj manuálne zálohy sú bez hesla a šifrované app kľúčom.",
      "Takú zálohu vie Raritio obnoviť aj na inom zariadení bez zadávania hesla.",
      "Staršie zálohy chránené heslom alebo viazané na pôvodné zariadenie sa dajú obnoviť naďalej."
    ]
  },
  {
    "version": "0.5.5",
    "date": "2026-11-01",
    "changes": [
      "Glass glow karta je vrátená presne do predchádzajúceho vzhľadu.",
      "Classic, Poke, Magic a Stone dostali vlastný glow efekt inšpirovaný Glass: jemný farebný podklad celej karty a zladený podklad pod názvom, popisom a cenou.",
      "Stone si zachováva zlatý glow podklad, ale už nie je prehnane presýtený."
    ]
  },
  {
    "version": "0.5.4",
    "date": "2026-11-01",
    "changes": [
      "Prvé hodnotenie už neotvára Nastavenia na začiatku, ale samostatné okno s postupom.",
      "Okno vysvetlí Ximilar, ponúkne otvorenie Settings → Token v systémovom prehliadači a hneď pole na vloženie API tokenu.",
      "Po uložení tokenu appka sama pokračuje na fotenie karty.",
      "Nastavenia ostávajú dostupné aj na neskoršiu zmenu tokenu."
    ]
  },
  {
    "version": "0.5.3",
    "date": "2026-11-01",
    "changes": [
      "Cena gradingu je v karte pri cene v tom istom riadku, textovo len G suma €, bez ďalšieho riadku.",
      "Opravené chýbajúce zobrazenie ceny pri niektorých ohodnotených kartách; dopĺňa sa aj po dotiahnutí PriceCharting cien.",
      "Magic, Stone a Glass majú názov karty od kraja rovnako ako Poke.",
      "Stone glow má zlatý podklad aj pod názvom, popisom a cenou.",
      "Glow podklad karty je farebne zladený aj v Classic, Poke a Magic, podobne ako v Glass."
    ]
  },
  {
    "version": "0.5.2",
    "date": "2026-11-01",
    "changes": [
      "Cena gradingu v zozname aj detaile sa berie podľa výslednej známky (napr. pri 8,5 z PSA 8), nie podľa maximálnej PSA 10 ceny.",
      "Viacslovné foil/reverse badge sa zalamujú do dvoch riadkov a už sa neprekrývajú s badge Pokémon."
    ]
  },
  {
    "version": "0.5.1",
    "date": "2026-11-01",
    "changes": [
      "Odkaz na Ximilar token sa otvára v predvolenom systémovom prehliadači, kde prihlásenie funguje.",
      "Spúšť fotoaparátu už pri nedostupnej kamere alebo počas spracovania nereaguje ticho; zobrazí sa hláška.",
      "Zachytenie fotky má timeout a ochranu proti dvojkliku, aby sa kamera nezasekla bez odozvy."
    ]
  },
  {
    "version": "0.5.0",
    "date": "2026-11-01",
    "changes": [
      "Nové AI ohodnotenie karty cez Ximilar: odfotíš prednú a zadnú stranu a appka odhadne grading.",
      "Pred odoslaním appka skontroluje rozlíšenie, svetlo, odlesky a ostrosť fotky.",
      "Výsledok obsahuje celkovú známku, stav a podskóre pre rohy, okraje, povrch a centrovanie.",
      "Hodnotenie môže bežať na pozadí; po dokončení appka zobrazí upozornenie s tlačidlom „Zobraziť hodnotenie“.",
      "Karty s hodnotením majú badge G x,x v zozname a dajú sa zoradiť podľa gradingu.",
      "Pri cene karty je nové fialové „Max. grading“ podľa najvyššej PriceCharting grade ceny.",
      "Ximilar token sa dá vložiť v Nastaveniach; free plán dáva 10 hodnotení mesačne.",
      "Opravené prepočítanie PriceCharting grade cien z USD do EUR."
    ]
  },
  {
    "version": "0.4.6",
    "date": "2026-10-31",
    "changes": [
      "Všetky ceny a súčty sú v eurách, symbol € je za číslom.",
      "Ceny v USD sa prepočítavajú aktuálnym kurzom pri aktualizácii cien.",
      "Drahé karty v Klasike a Stone dostali výraznejší glow rám.",
      "Glass už nezafarbuje celé lacné illustration karty; pastelový efekt má len glow.",
      "Poke nameplate je celý vnútri karty a viac textu sa vmestí.",
      "Vypnuté označovanie textu dlhým podržaním a jemnejší efekt stlačenia tlačidiel.",
      "Zvýšená citlivosť nakláňania kariet.",
      "Tlačidlá Zoradiť a Presúvať sú nižšie.",
      "Skryté štatistiky zobrazujú používanie tém a najpopulárnejšiu tému.",
      "SQL migrácia pre témy je v 2026-10-31_public_stats.sql."
    ]
  },
  {
    "version": "0.4.5",
    "date": "2026-10-31",
    "changes": [
      "Výrazné zrýchlenie Glass témy: karty už nepoužívajú drahý per-card blur.",
      "Glass glow je v zozname statický; animácia zostáva len pri detaile karty.",
      "Odstránené blur vrstvy z headeru, navigácie, modálov a tlačidiel.",
      "Glow efekty ostatných tém používajú ľahšie transform/opacity animácie.",
      "Odstránené fixné pozadie a zbytočné box-shadow prechody.",
      "Vylepšené načítavanie: žiadne zbytočné prekreslenie lajkov a pauza pollingu na pozadí.",
      "Respektovanie systémového zníženia animácií."
    ]
  },
  {
    "version": "0.4.4",
    "date": "2026-10-31",
    "changes": [
      "Pribudla téma Glass inšpirovaná priehľadným iPhone sklom.",
      "Glass má vlastné rarity rámiky, priehľadné karty a prismatický glow efekt.",
      "Stone dostal výraznejší pohyblivý ember efekt pri drahých kartách.",
      "Poke má názvy kariet zarovnané doľava a širšie nameplate bez zbytočných okrajov.",
      "Všetky témy naďalej používajú vlastné efekty drahých kariet."
    ]
  },
  {
    "version": "0.4.3",
    "date": "2026-10-31",
    "changes": [
      "Zdieľané, detaily zdieľaných balíkov a detail karty používajú zvolenú tému.",
      "Poke má energický červeno-žltý efekt drahých kariet.",
      "Magic má arkanálny zlato-tealový efekt.",
      "Stone má jemný kamenný ember efekt.",
      "Klasika si zachováva pôvodnú zlatú žiaru.",
      "Efekt sa dá vypnúť v Nastaveniach."
    ]
  },
  {
    "version": "0.4.2",
    "date": "2026-10-31",
    "changes": [
      "Poke a Magic majú rarity rámiky a výraznejšie menovky kariet.",
      "Poke používa Pokémon nameplate, Magic MTG serifovú menovku so zlatým lemom.",
      "Hlavička Poke a Magic je výraznejšia a farebnejšia.",
      "Legenda rarity cez „i“ má popisy podľa zvolenej témy.",
      "História verzií už nemá viditeľný náznak kliknutia.",
      "Zmena témy už nezobrazuje toast.",
      "Update dialóg zobrazuje zmeny verzie, ktorá sa ide nainštalovať.",
      "Skryté štatistiky počítajú aktívnych používateľov namiesto prázdnych testovacích profilov."
    ]
  },
  {
    "version": "0.4.1",
    "date": "2026-10-31",
    "changes": [
      "Štyri témy: Klasika, Poke, Magic a Stone.",
      "Klasika je predvolená a presne zachováva pôvodný vzhľad.",
      "Poke má červeno-žlté rámiky a energy pozadie.",
      "Magic má MTG card-back atmosféru so zlatým rámom.",
      "Stone je samostatná Hearthstone inšpirácia s vyrezávaným rámom.",
      "Zoradenie je pri „Vlastné“ kompaktné, pri inom type na celú šírku.",
      "Skryté štatistiky sa otvoria 8 klikmi na „História“ v histórii verzií.",
      "Štatistiky: stiahnutia, používatelia, zdieľania, karty, priatelia a lajky."
    ]
  },
  {
    "version": "0.3.22",
    "date": "2026-10-31",
    "changes": [
      "Výber vizuálu karty je väčší a presunutý dole vedľa typu a ceny.",
      "Názov balíka v hlavičke je väčší a výraznejší.",
      "Zoradenie má „ZORADIŤ“ a „Vlastné“ v jednom riadku a rovnakú šírku ako „Presúvať“.",
      "Tlačidlo „...“ je pred obnovou cien.",
      "Väčšia ikonka ceruzky v „Spravovať balík“.",
      "Prehľad má nové štatistiky: priemerná cena, duplikáty, prírastky za 30 dní, holo/reverse a naj balíky."
    ]
  },
  {
    "version": "0.3.21",
    "date": "2026-10-31",
    "changes": [
      "Skener je opäť jednoduchý pevný rámik 63 : 88 s manuálnou spúšťou.",
      "Odstránená dynamická detekcia hrán a balík flutter_better_scanner.",
      "OCR ide raz na výrez z rámika; latin model má prednosť.",
      "Detaily a cena sa načítajú len pre vybranú kartu, nie pre všetkých 6.",
      "Hľadanie je rýchlejšie a stále zobrazí až 6 návrhov.",
      "Výber Normal / Holo / Reverse Holo zostáva."
    ]
  },
  {
    "version": "0.3.20",
    "date": "2026-10-31",
    "changes": [
      "V spodnom náhľade pribudol výber vizuálu karty, ak má karta viac variantov.",
      "Výber mení Normal / Holo / Reverse Holo, cenu a obrázok variantu.",
      "Vybraný variant sa uloží spolu s kartou."
    ]
  },
  {
    "version": "0.3.19",
    "date": "2026-10-31",
    "changes": [
      "OCR už nepoužíva generický auto-crop skenera; vracia sa osvedčený výrez na kartu.",
      "Pridané viac variantov výrezu a záložné OCR.",
      "Detekcia karty kontroluje pomer strán 63 : 88, takže odmietne TV, stôl alebo podložku.",
      "Automatické zachytenie sa spustí len pri karte so správnym pomerom.",
      "Výsledky zobrazujú typ karty: Pokémon / Trainer / Energy / MTG.",
      "Spodný rad zobrazí všetky dostupné návrhy, až 6 kariet."
    ]
  },
  {
    "version": "0.3.18",
    "date": "2026-10-31",
    "changes": [
      "Skener je celý na šírku aj výšku obrazovky, bez čiernych pásov.",
      "Výraznejší neonový rámik s rohovými akcentmi a stmavením okolia.",
      "Automatické zachytenie je citlivejšie na menšie karty.",
      "Rozpoznávanie skúsi aj záložný výrez, keď sa karta nedetekuje celá.",
      "Vyššie rozlíšenie spracovania pre lepšie OCR."
    ]
  },
  {
    "version": "0.3.17",
    "date": "2026-10-31",
    "changes": [
      "Skener má dynamický rámik, ktorý sleduje obrys karty.",
      "Automatické zachytenie, keď je karta zaostrená a stabilná.",
      "Po zachytení sa zobrazia 2–3 návrhy karty priamo v skeneri.",
      "Kartu pridáš jedným tlačidlom do aktuálneho balíka a skenuješ ďalej.",
      "Ak rozpoznanie zlyhá, skener ponúkne staré ručné hľadanie.",
      "Ponechaný manuálny spúšť, blesk, zoom a galéria."
    ]
  },
  {
    "version": "0.3.16",
    "date": "2026-10-31",
    "changes": [
      "Účet už neobsahuje email; zostáva anonymný Supabase účet, prezývka a vygenerovaný friend kód.",
      "Pribudla možnosť zmazať účet a všetky zdieľané dáta.",
      "RLS: share token je dostupný len ownerovi, odobratý kamoš stratí prístup a opravené je hromadné nastavenie kamošov.",
      "Externé odkazy (PriceCharting, eBay a ďalšie) sa otvárajú v oddelenom prehliadači s funkčným tlačidlom Späť.",
      "WebView má CSP, obrázky a externé URL sú sanitizované.",
      "Aktualizácie overujú nielen SHA256, ale aj podpis APK.",
      "Zálohy sú šifrované heslom (manuálne) alebo kľúčom zariadenia (automatické) a obsahujú profil, prihlásenie, zdieľania aj nové polia kariet.",
      "Opravené rozloženie hlavičky, širšie like srdce a nový full-screen skener s výberom typu, zoomom a galériou.",
      "Aktualizované závislosti (camera, ML Kit, intl, mobile_scanner a ďalšie).",
      "Pred použitím je potrebné spustiť SQL migráciu supabase/2026-10-31_account_privacy.sql."
    ]
  },
  {
    "version": "0.3.15",
    "date": "2026-10-29",
    "changes": [
      "Ikonky nastavení a obnovy cien sú hore; názov balíka, ... a cena sú pod nimi.",
      "Like srdce je širšie.",
      "Prevedenie sa vyberá kliknutím na políčko Prevedenie; samostatné ďalšie pole zmizlo.",
      "Na výber sú len prevedenia, ktoré karta naozaj má (Normal, Reverse Holo, Holo, Cosmos, set-logo a podobne).",
      "Pri zmene prevedenia sa načíta cena a obrázok konkrétneho variantu.",
      "Cena sa už neberie ako maximum zo všetkých variantov; odstránil sa falošný set-logo variant z bežnej ceny.",
      "Ceny z Cardmarketu sa zobrazujú v €."
    ]
  },
  {
    "version": "0.3.14",
    "date": "2026-10-29",
    "changes": [
      "Názov balíka a cena sú v jednom riadku, tlačidlo ... je vedľa názvu.",
      "Ceruzka a + pribudli z hlavičky preč; premenovanie je v menu balíka cez ceruzku.",
      "V detaile karty sa dá ručne zvoliť prevedenie (Normal, Holo, Reverse, Gold a ďalšie).",
      "Ceny sa prioritne ťahajú z Cardmarketu; PriceCharting je len núdzová alternatíva.",
      "História cien už neobsahuje PriceCharting skoky a staré chybné body sa čistia.",
      "Android tlačidlo Späť zatvorí otvorené okno namiesto ukončenia aplikácie."
    ]
  },
  {
    "version": "0.3.13",
    "date": "2026-10-29",
    "changes": [
      "Názov balíka a cena sú v jednom riadku, tlačidlo ... je vedľa názvu.",
      "Ceruzka a + pribudli z hlavičky preč; premenovanie je v menu balíka cez ceruzku.",
      "V detaile karty sa dá ručne zvoliť prevedenie (Normal, Holo, Reverse, Gold a ďalšie).",
      "Ceny sa prioritne ťahajú z Cardmarketu; PriceCharting je len núdzová alternatíva.",
      "História cien už neobsahuje skoky z PriceChartingu a staré PriceCharting body sa čistia.",
      "Android tlačidlo Späť zatvorí otvorené okno namiesto ukončenia aplikácie."
    ]
  },
  {
    "version": "0.3.12",
    "date": "2026-10-29",
    "changes": [
      "Po pridaní naskenovanej karty sa appka vráti rovno do skenera na ďalšiu kartu.",
      "Po pridaní karty sa vyhľadávacie pole vyčistí, aby tam starý text nezostával.",
      "Opravené zobrazovanie detailu karty: názov poľa a hodnota už nie sú zlepené (napr. Rarita / Rare).",
      "V Nastaveniach pribudla História verzií s prehľadom zmien jednotlivých vydaní."
    ]
  },
  {
    "version": "0.3.11",
    "date": "2026-10-29",
    "changes": [
      "Detaily mojich kariet sú v rovnakých obdĺžnikových kartách ako zdieľané karty.",
      "Zdieľaný detail karty obsahuje rovnaké údaje ako môj detail: jazyk, edíciu, raritu, prevedenie, číslo, autora, cenu a zdroj ceny.",
      "Like srdce je v pravom dolnom rohu, väčšie a bez čierneho rámčeka.",
      "Zdieľané karty majú holo efekt – nakláňanie podľa telefónu, odlesky a reakciu na potiahnutie prstom."
    ]
  },
  {
    "version": "0.3.10",
    "date": "2026-10-29",
    "changes": [
      "Opravené prevedenie kariet: skener už nedáva každú kartu ako Reverse Holo.",
      "Základné prevedenie (Normal / Holo) má prednosť pred reverse variantom.",
      "Reverse sa zobrazí len vtedy, keď je jediné dostupné prevedenie karty.",
      "Zlaté, rainbow a iné špeciálne prevedenia zostávajú prioritné."
    ]
  },
  {
    "version": "0.3.9",
    "date": "2026-10-29",
    "changes": [
      "Zdieľané balíky pribudli do výberu balíkov pod moje balíky a tlačidlo Vytvoriť nový balík.",
      "Zdieľané balíky majú badge od koho sú a otvárajú sa v rovnakom detaile.",
      "Kliknutie na kartu v zdieľanom balíku otvorí detail karty.",
      "Like badge je v spodnom rohu karty; owner vidí lajky na svojich kartách.",
      "Záloha už nezobrazuje zbytočný toast, stav zostáva pod tlačidlom.",
      "Skenovanie je celoobrazovkové, s väčším rámom, rohmi, bleskom a vyšším rozlíšením.",
      "OCR sa robí na oreze karty, čo zlepšuje presnosť hľadania."
    ]
  },
  {
    "version": "0.3.8",
    "date": "2026-10-29",
    "changes": [
      "Pri zdieľaní balíka sa dá vybrať konkrétnych kamošov bez skenovania.",
      "Kamoši môžu dať like karty v zdieľanom balíku a like môžu aj odobrať.",
      "Počet like je viditeľný pri karte; owner vidí počty, kamoši môžu lajkovať.",
      "Likes sa čistia, keď karta zmizne zo zdieľaného balíka.",
      "Landing page po inštalácii pripomenie návrat a otvorenie kódu bez skenovania."
    ]
  },
  {
    "version": "0.3.7",
    "date": "2026-10-29",
    "changes": [
      "QR kódy pre zdieľanie a pozvánky fungujú cez HTTPS stránku.",
      "Pri mojom profile pribudla ikonka Môj QR kód.",
      "Ak kamoš Raritio nemá, stránka mu ponúkne aktuálne APK na stiahnutie.",
      "Pridaná jednoduchá Raritio landing page na GitHub Pages.",
      "Opravené načítanie QR z webového odkazu v appke."
    ]
  },
  {
    "version": "0.3.6",
    "date": "2026-10-29",
    "changes": [
      "Moderné výberové okno radenia kariet namiesto natívneho selectu.",
      "Zálohy sa ukladajú do Downloads/Raritio.",
      "Automatické aj manuálne zálohy sa v Downloads držia maximálne 5.",
      "Opravené a doplnené Supabase RLS migrácie."
    ]
  },
  {
    "version": "0.3.5",
    "date": "2026-10-29",
    "changes": [
      "Opravené RLS pravidlá pre zdieľané balíky (infinite recursion).",
      "Opravené pridávanie a odoberanie kamošov.",
      "Manuálna kontrola aktualizácií v Nastaveniach.",
      "Zdieľaný zoznam sa automaticky obnovuje každých 30 sekúnd.",
      "Doplnené bezpečnejšie Supabase migrácie."
    ]
  },
  {
    "version": "0.3.4",
    "date": "2026-10-29",
    "changes": [
      "Prvý Raritio beta build.",
      "Rebrand z Holodex TCG na Raritio.",
      "Nový package sk.zdenoiva.raritio.",
      "Nová ikona aplikácie.",
      "Nové číslovanie verzií: 0.3.4 bez zátvoriek.",
      "Vlastné balíky, radenie a presúvanie kariet.",
      "Vlastné fotky kariet s badge Custom.",
      "Zdieľané balíky cez Supabase (read-only pre kamošov).",
      "QR kódy, Android share menu a friend kódy.",
      "Automatická kontrola aktualizácií z GitHub Releases.",
      "Supabase keepalive workflow pre free tier."
    ]
  }
];
