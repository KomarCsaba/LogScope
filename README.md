# LogScope

[English documentation](README.en.md)

A LogScope Perlben írt parancssori eszköz Apache és Nginx hozzáférési naplók elemzésére. A Combined Log Format sorait olvassa. Megmutatja, mely címeket kérik a legtöbbször, mely végpontokon keletkezik szerverhiba, és mely IP-címekről érkezik rövid idő alatt sok kérés. A jelentésben minden jelzés mellett ott a megfigyelt kérések száma.

## Gyors kezdés

A futtatáshoz legalább Perl 5.20 és a függőségek telepítéséhez `cpanm` szükséges. Windowson a Strawberry Perl használható. A projekt gyökérkönyvtárában futtasd a következő parancsokat:

```sh
cpanm --installdeps --with-develop .
perl bin/logscope --input sample_data/access.log --auth-threshold 3 --burst-threshold 3 --window 10
prove -lr t
```

A mintanapló kilenc sorából nyolc érvényes. A három kliensnek küldött válaszok összesen 3148 bájtot tesznek ki. A jelentésben a `/checkout` két szerverhibával szerepel. A `198.51.100.8` címről három elutasított bejelentkezési kérés érkezett öt másodperc különbséggel az első és az utolsó között. Ugyanez a három kérés mindkét beállított jelzési küszöböt eléri.

## Használat

```sh
# A húsz leggyakoribb találat az összes illeszkedő napló alapján.
# Az idézőjelek közé tett fájlminta Windowson is használható.
perl bin/logscope --input "logs/*.log" --top 20 --progress

# Egy adott UTC-nap POST kéréseinek mentése új JSON-fájlba.
perl bin/logscope --input sample_data/access.log --from 2026-12-01 --to 2026-12-01 --method POST --format json --output traffic.json

# Exportálás CSV-be a section, label és value oszlopokkal.
perl bin/logscope --input sample_data/access.log --format csv --output traffic.csv

# Tömörített napló feldolgozása a szabványos bemenetről, ha elérhető a gzip.
gzip -dc access.log.1.gz | perl bin/logscope --input - --top 5

# A meglévő sorok feldolgozása, majd a fájl követése. Leállítás: Ctrl+C.
perl bin/logscope --input /var/log/nginx/access.log --follow --interval 5
```

Az összes kapcsolót a `perl bin/logscope --help` listázza. A terminálon csak azok az órák jelennek meg, amelyekben volt forgalom. A JSON- és a CSV-jelentés mind a 24 UTC-órát tartalmazza. A feldolgozás állapotáról szóló üzenetek a szabványos hibakimenetre kerülnek, így a jelentés továbbadható egy másik programnak. A `--output` új fájlt hoz létre. Ha a megadott név már foglalt, a program hibát jelez.

### A jelentés értelmezése

| Mutató | Számítás |
| --- | --- |
| Kérések száma | A dátum- és metódusszűrőnek megfelelő érvényes sorok száma. A dátumtartomány mindkét széle beleszámít, a metódusnál a kis- és nagybetűk különböznek. Beolvasott sorok = figyelembe vett kérések + kiszűrt sorok + hibás sorok. |
| Kérés célja | A naplóban szereplő cél a lekérdezési paraméterekkel együtt. A `/items?page=1` és a `/items?page=2` külön sorban szerepel. |
| Adatforgalom | A naplózott válaszméretek összege bájtban. A méret helyén álló kötőjel nullának számít. |
| Hibák | A 400–499 közötti állapotkód klienshibát, az 500–599 közötti szerverhibát jelöl. A hibás URL-ek rangsorába csak a szerverhibák számítanak bele. |
| Nagy forgalmú IP-cím | Az összes bemenetet együtt véve a kérésszám meghaladja a `--request-threshold` értékét. Az alapérték 1000, így az első jelzés 1001 kérésnél jelenik meg. |
| Ismételt elutasítás | Egy IP-cím legalább `--auth-threshold` alkalommal kapott 401-es vagy 403-as választ. A két kód együtt számít. Az alapérték 5. |
| Rövid forgalmi csúcs | Egy IP-címről bármely `--window` másodperces időablakban legalább `--burst-threshold` kérés érkezett. Alapértelmezésben ez 100 kérés 60 másodperc alatt. Címenként a legnagyobb érték jelenik meg. |

A rangsorok szakaszonként legfeljebb `--top` találatot tartalmaznak. Holtversenynél a címke szerinti sorrend dönt. CSV-exportnál a program aposztrófot tesz a képletként értelmezhető cellák elé. Például az `=1+1` cél a CSV-ben `'=1+1` alakban szerepel. Ha a pontos eredeti szövegre van szükséged, használd a JSON-exportot.

## Eligazodás a kódban

A feldolgozást a mintanapló első `/login` sorától érdemes követni. A `parse_line` az `01:00:00 +0100` időpontot UTC szerinti éjfélre váltja. Az `ingest` frissíti az URL és a kliens kérésszámlálóját, a 401-es válasz miatt pedig a kliens elutasításszámlálóját is. Jelentéskészítéskor az `activity_report` ezt a kérést a következő két bejelentkezési kísérlettel együtt értékeli. A `render` állítja elő a kiválasztott kimeneti formátumot.

| Fájl | Feladat |
| --- | --- |
| [bin/logscope](bin/logscope) | Ellenőrzi a parancssori argumentumokat, olvassa a bemenetet, és összehangolja a feldolgozást és a jelentés kiírását. |
| [Parser.pm](lib/LogScope/Parser.pm) | Ellenőrzi a naplósort, és a naplózott időeltolásból kiszámítja az UTC-időpontot. IPv4- és IPv6-címeket fogad el, az egyenértékű IPv6-alakokat egységesíti, és kezeli az idézőjeles mezőkben a fordított perjellel védett karaktereket. |
| [Analyzer.pm](lib/LogScope/Analyzer.pm) | Memóriában tartja az összesített és az óránkénti számlálókat. Az IP-címenkénti, a kérési célonkénti és az IP-címenként másodpercre bontott darabszámokat előkészített SQL-utasításokkal frissíti egy ideiglenes SQLite-adatbázisban. |
| [Security.pm](lib/LogScope/Security.pm) | IP-címenként számolja a gördülő időablakba eső kéréseket. Egy 60 másodperces ablakból a záró időpontnál pontosan 60 másodperccel korábbi esemény már kimarad. Az eredmény független a fájlok sorrendjétől. |
| [Reporter.pm](lib/LogScope/Reporter.pm) | Az összesítésekből terminálon olvasható szöveget, JSON-t vagy CSV-t készít. |
| [Follower.pm](lib/LogScope/Follower.pm) | Követi a fájl változásait. A félbemaradt sorokat megőrzi a következő olvasásig. Átnevezéses naplórotációkor végigolvassa a régi fájlt, a csonkolást pedig a korábban olvasott bájtok ellenőrzésével érzékeli. |

A feldolgozó HTTP-metódust, kérési célt és HTTP-verziót vár. A teljes kérés helyén álló kötőjel, az érvénytelen dátum vagy az eltérő naplóformátum hibás sornak számít. A bemenetet UTF-8-ként olvassa, az érvénytelen bájtsorozatokat helyettesítő karakterrel jelöli. A szabványos Combined Log Format nem tartalmaz válaszidőt.

### A követési mód korlátai

A `--follow` minden jelentésben a futás kezdete óta beolvasott kéréseket összesíti. A korábbi csúcs ezért akkor is látható, amikor az érintett kliens már nem küld kéréseket. Az ideiglenes adatbázis mérete az egyedi kliensek, a kérési célok és a forgalmat tartalmazó IP-cím–másodperc párok számával nő. A memóriaigényt a leghosszabb bemeneti sor és a kért rangsor hossza is befolyásolja.

Unix alatt az eszközazonosító és az inode alapján ismeri fel a program, hogy átnevezés után új fájl került a régi helyére. Az időszakos ellenőrzés miatt kimaradhat egy írás, ha a régi fájl végigolvasása és az átváltás után érkezik. A csonkolás is észrevétlen maradhat, ha az újraírás az ellenőrzött helyen pontosan ugyanazokat a bájtokat állítja helyre.

## Tesztek

A Test2::V0 tesztcsomagot a `prove -lr t` paranccsal futtathatod. Ugyanezt futtatja a GitHub Actions Ubuntu alatt minden push és pull request esetén. A tesztek többek között az UTC-naphatárokat, a törtórás időeltolásokat, a hibás sorokat, a szűrést, a holtversenyeket, az átfedő időablakokat és a küszöbértékek pontos elérését ellenőrzik. Külön esetek vizsgálják a részleges írást, a csonkolást, a Unix-féle naplórotációt, az egymás utáni jelentéseket, a 256 KiB-os mezőket, az UTF-8-kimenetet és a képletszerű CSV-cellákat.

## Teljesítménymérés

A `perl bench/follow-baseline.pl` reprodukálja a követési módban használt összesítés és jelentéskészítés terhelését. Pozitív egész argumentummal a bemeneti sorok száma is megadható. A program ideiglenes naplót készít 4096 klienssel, 1000 kérési céllal és naplózott másodpercenként 100 kéréssel. A feldolgozás minden 20 000. sor után és a fájl végén összesített szöveges jelentést készít.

Egy windowsos mérésben Strawberry Perl 5.42.3 és SQLite 3.51.1 mellett **120 000 kérés feldolgozása és hat jelentés elkészítése 6,799 másodpercet** vett igénybe. A folyamat legnagyobb rezidens memóriahasználata **33 976 320 bájt (32,40 MiB)**, a fő SQLite-fájl végső mérete **2 899 968 bájt (2,77 MiB)** volt.

| Feldolgozott kérések | A jelentés kiszámítása és formázása | A fő SQLite-fájl mérete |
| ---: | ---: | ---: |
| 20 000 | 42 ms | 589 824 bájt |
| 40 000 | 78 ms | 1 036 288 bájt |
| 60 000 | 96 ms | 1 531 904 bájt |
| 80 000 | 143 ms | 1 966 080 bájt |
| 100 000 | 179 ms | 2 445 312 bájt |
| 120 000 | 190 ms | 2 899 968 bájt |

Az időmérés az elemző indítását, a fájl olvasását, a sorok feldolgozását, az összesítést és a jelentések formázását foglalja magában. A tesztnapló előállítása, a fájlváltozások figyelése és a terminálra írás ezen kívül esik. A memóriacsúcs a folyamat teljes élettartamára vonatkozik, így a bemenet előállítását is tartalmazza. A mérőprogram Windowson a csúcsmunkakészletet, Linuxon a `VmHWM` értékét olvassa ki. Ha a mutató nem érhető el, a JSON-ban `null` szerepel.

A táblázat a fő adatbázisfájl tényleges hosszát mutatja, a tranzakciós napló és az SQLite ideiglenes segédfájljai nélkül. A terhelési teszt a darabszámokat ellenőrzi. A futási idők összehasonlítási alapot adnak, ha később adatmegőrzési korlátot vagy lépésenként frissített csúcsszámítást vezetnél be.

## Licenc

[MIT](LICENSE)
