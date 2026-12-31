import '../detection/suggestions.dart';
import '../incidents/incident.dart';
import '../sites/site.dart';

/// Rapport préparé sur le téléphone, sans réseau, à partir du texte de la note et de ce que montrent les photos.
/// Des règles simples et vérifiables, pas un modèle de langage : il pèserait plus d'un gigaoctet.
/// Tout reste modifiable ; ce qui n'est pas dans la note est demandé à l'inspecteur.
class LocalReport {
  static AiDraft build({required String note, required Set<String> seen, required String photos, List<Site> sites = const [], Site? chosen}) {
    final text = note.trim();
    final (type, severity) = classify(text, seen);
    final where = place(text);
    final site = siteIn(text, sites);
    final description = [if (text.isNotEmpty) _sentence(text), if (photos.isNotEmpty) photos].join('\n');
    return AiDraft(
      status: 'done',
      title: _title(type, where, text),
      description: description,
      type: type,
      suggestedSeverity: severity,
      place: where.isEmpty ? null : where,
      suggestedSiteId: site?.id,
      suggestedSiteName: site?.name,
      suggestedZoneId: zoneIn(text, (site ?? chosen)?.zones ?? const [])?.id,
      missingFields: [if (type == IncidentType.other) 'type', if (where.isEmpty) 'place'],
    );
  }

  static final _anyGas = RegExp(r"(?<![a-z])(gaz|gas|h2s|gpl|gnl|butane|propane|methane)(?![a-z])|غاز|ڨاز|قاز");
  static final _over = RegExp(r"(?<!pas )(?<!pas encore )(?<!not )(?<!not yet )(?<![a-z])(eteinte?s?|maitrisee?s?|sous controle|extinguished|under control|hier|yesterday|exercice|drill)(?![a-z])|تم اطفاء|تحت السيطره|تمرين|البارح");

  /// Même règle que le serveur, en plus simple : feu, fumée ou gaz, grave, et pas déjà maîtrisé.
  static bool mustEvacuate(String note, IncidentType? type, Severity? severity) {
    if (severity != Severity.high && severity != Severity.critical) return false;
    final t = fold(note);
    if (_over.hasMatch(t)) return false;
    return type == IncidentType.fire || type == IncidentType.smoke || type == IncidentType.leak && _anyGas.hasMatch(t);
  }

  static String _title(IncidentType type, String where, String note) {
    if (type == IncidentType.other) {
      final words = note.split(RegExp(r'\s+'));
      return _sentence(words.take(8).join(' ')) + (words.length > 8 ? '…' : '');
    }
    return where.isEmpty ? type.label : '${type.label} : ${where.split(',').first}';
  }

  static String _sentence(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// Minuscules sans accents ni variantes de l'alef, une lettre pour une lettre : les positions restent les mêmes.
  static String fold(String s) {
    final b = StringBuffer();
    for (final c in s.toLowerCase().split('')) {
      final i = _from.indexOf(c);
      b.write(i < 0 ? c : _to[i]);
    }
    return b.toString();
  }

  static const _from = "àâäáãéèêëíìîïóòôöõúùûüçñ’`ýœæأإآٱىةگ";
  static const _to = "aaaaaeeeeiiiiooooouuuucn''yoaاااايهك";

  /// Type et gravité. Les événements passent avant les constats : « a glissé sur une flaque » est une chute.
  static (IncidentType, Severity) classify(String note, [Set<String> seen = const {}]) {
    final all = fold(note);
    final noInjury = _noInjury.hasMatch(all);
    final t = all.replaceAll(_noise, ' ').replaceAll(_noInjury, ' ');
    bool has(RegExp r) => r.hasMatch(t);
    final type = has(_near) || (has(_dropped) && noInjury)
        ? IncidentType.nearMiss
        : has(_spark)
            ? IncidentType.electrical
            : (has(_fire) || has(_ignition)) && !(_noFlame.hasMatch(all) && has(_smoke))
                ? IncidentType.fire
                : has(_smoke)
                    ? IncidentType.smoke
                    : has(_slipped)
                        ? IncidentType.fall
                        : has(_ppe)
                            ? IncidentType.ppe
                            : has(_board) && !has(_gas) && !has(_crude) && !(has(_oil) && !RegExp(r'\bwater\b|\beau\b').hasMatch(t))
                            ? IncidentType.electrical
                            : has(_spill)
                                ? IncidentType.spill
                                : has(_leak)
                                    ? IncidentType.leak
                                    : has(_electric)
                                        ? IncidentType.electrical
                                        : has(_height)
                                            ? IncidentType.fall
                                            : has(_puddle)
                                                ? IncidentType.spill
                                                : null;
    // La note ne dit rien de reconnaissable : ce que montre la photo.
    if (type == null) {
      final guess = guessFromDetections(seen);
      return (guess?.type ?? IncidentType.other, guess?.severity ?? Severity.low);
    }
    final litres = _litres(t);
    final severity = switch (type) {
      IncidentType.fire => has(_dead) || has(_ignition) || (has(_storage) && !noInjury && has(_gas)) ? Severity.critical : Severity.high,
      IncidentType.smoke => RegExp('blanche|white|ابيض').hasMatch(t) ? Severity.medium : Severity.high,
      IncidentType.electrical => has(_dead) ? Severity.critical : has(_temporary) ? Severity.medium : Severity.high,
      IncidentType.nearMiss =>
        (has(_dropped) && !RegExp(r'\bcle\b|outil|tool|wrench').hasMatch(t)) || RegExp('recule|camion|truck').hasMatch(t) ? Severity.high : Severity.medium,
      IncidentType.ppe => has(_calm) ? Severity.low : has(_lifting) ? Severity.high : Severity.medium,
      IncidentType.fall => has(_slipped)
          ? (has(_dead) ? Severity.critical : noInjury ? Severity.low : has(_minor) ? Severity.medium : Severity.high)
          : (has(_high10) ? Severity.critical : Severity.high),
      IncidentType.leak => has(_toxic)
          ? Severity.critical
          : has(_gas)
              ? Severity.high
              : has(_small) || (litres ?? 99) <= 5 || has(_oil)
                  ? Severity.medium
                  : Severity.high,
      IncidentType.spill => has(_large) || (litres ?? 0) >= 150 || (has(_crude) && (litres ?? 100) >= 100)
          ? Severity.critical
          : (litres ?? 99) <= 10 || has(_small)
              ? Severity.low
              : Severity.medium,
      IncidentType.other => Severity.low,
    };
    return (type, severity);
  }

  /// Lieux cités dans la note, recopiés tels quels : deux au plus.
  static String place(String note) {
    final t = fold(note), found = <String>[];
    for (final m in _place.allMatches(t)) {
      final words = note.substring(m.start, m.end).trim().split(RegExp(r'\s+')).take(7).join(' ').replaceAll(RegExp(r'^[ -]+|[ -]+$'), '');
      if (words.isNotEmpty && !found.any((f) => f.toLowerCase().contains(words.toLowerCase()))) found.add(words);
      if (found.length == 2) break;
    }
    if (found.isEmpty) found.addAll(_tag.allMatches(t).map((m) => note.substring(m.start, m.end)).toSet().take(2));
    return found.join(', ');
  }

  /// Site nommé dans la note, même un peu déformé (« El Borna »). Rien si deux sites se valent.
  static Site? siteIn(String note, List<Site> sites) {
    List<String> words(String s) => fold(s).split(RegExp(r"[^a-z0-9\u0600-\u06FF]+")).where((w) => w.isNotEmpty).toList();
    final said = words(note);
    Site? best;
    var score = 1.0, tie = false;
    for (final s in sites) {
      final key = words(s.name).where((w) => !_generic.contains(w)).toList();
      final name = key.join(' ');
      if (name.length < 4) continue;
      for (var i = 0; i + key.length <= said.length; i++) {
        final heard = said.sublist(i, i + key.length).join(' ');
        final d = _distance(name, heard) / name.length;
        if (d > (name.length < 6 ? 0.17 : 0.25)) continue;
        if (d < score) {
          score = d;
          best = s;
          tie = false;
        } else if (d == score && best?.id != s.id) {
          tie = true;
        }
      }
    }
    return tie ? null : best;
  }

  /// Zone nommée telle quelle dans la note ; le nom le plus long gagne (« Puits EB-12 » avant « Puits »).
  static SiteZone? zoneIn(String note, List<SiteZone> zones) {
    String flat(String s) => ' ${fold(s).replaceAll(RegExp(r"[^a-z0-9\u0600-\u06FF]+"), ' ').trim()} ';
    final said = flat(note);
    final found = [for (final z in zones) if (flat(z.name).trim().length >= 3 && said.contains(flat(z.name))) z]..sort((a, b) => b.name.length - a.name.length);
    return found.firstOrNull;
  }

  static const _generic = {'champ', 'de', 'du', 'd', 'des', 'la', 'le', 'l', 'les', 'terminal', 'plateforme', 'usine', 'raffinerie', 'concession', 'station', 'gaz', 'petrolier', 'petroliere', 'siege', 'etap'};

  static int _distance(String a, String b) {
    var row = List.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final next = [i];
      for (var j = 1; j <= b.length; j++) {
        final swap = row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
        final gap = (row[j] < next[j - 1] ? row[j] : next[j - 1]) + 1;
        next.add(swap < gap ? swap : gap);
      }
      row = next;
    }
    return row.last;
  }

  static int? _litres(String t) {
    final m = RegExp(r'(\w+)(?: (cents?|hundred))? (?:litres?|liters?|لتر)').firstMatch(t);
    if (m == null) return null;
    final v = int.tryParse(m[1]!) ?? _numbers[m[1]];
    return v == null ? null : m[2] != null && v < 100 ? v * 100 : v;
  }

  static const _numbers = {'un': 1, 'une': 1, 'deux': 2, 'trois': 3, 'quatre': 4, 'cinq': 5, 'six': 6, 'sept': 7, 'huit': 8, 'neuf': 9, 'dix': 10, 'quinze': 15, 'vingt': 20, 'trente': 30, 'quarante': 40, 'cinquante': 50, 'soixante': 60, 'cent': 100, 'cents': 100, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'ten': 10, 'twenty': 20, 'thirty': 30, 'fifty': 50, 'hundred': 100};

  static const _letter = r'\w\u0600-\u06FF';
  static const _placeWords = r"derrick|bac|pompe|puits|forage|zone|unite|salle de controle|salle|local|quai|pipeline|ligne|plate-?forme|champ|terminal|atelier|reservoir|compresseur|separateur|torche(?:re)?|vanne|station|depot|parc|citerne|manifold|echafaudage|rack|groupe electrogene|generateur|escalier|armoire|bureau|cloture|cuisine|magasin|entrepot|hangar|batiment|usine|tour|tunnels?|pont|chantier|secteur|raffinerie|bateau|trottoir|centrale|terrain|poste|laboratoire|base de vie|parking|portail|chaudiere|four|colonne|ballon|echangeur|plancher|passerelle|tank|pump|well|platform|area|room|house|floor|gate|warehouse|kitchen|camp|yard|deck|rig|flare|separator|compressor|generator|office|line|workshop|building|tower|tanks|pumps|pit|trench(?:es)?|desk|section|bay|basement|store|plant|dock|jetty|refinery|entrance|corridor|stairs|staircase|shed|unit|منطقه|مضخه|المضخه|خزان|الخزان|غرفه|محطه|المحطه|مولد|المولد|الشعله|بئر|البئر|الحفر|الورشه|المخزن|المكتب|الرصيف|الانبوب|الصمام|البارك|البومبه|اللوكال|الجينيراتور|التورشار|الشانطي|الديبو|الماڨازان|المڨازه|الكومبرسور|الاتوليي|المصنع|المبني|مبني|المستودع|مستودع|الموقع|المدخل|المنصه|منصه|الميناء|المصفاه|الساحه|الممر|السلم|القاعه|المختبر|انبوب|خط";
  static final _place = RegExp('(?<![$_letter])(?:$_placeWords)(?![$_letter])' r"(?:(?!\s(?:et|avec|ou|qui|il|elle|ils|on|mais|car|donc|pendant|pour|sans|and|with|without|during|while|near|و|اثناء|وقت|بلا|بدون)\s)[^,.;:!?،\n]){0,40}");
  static final _tag = RegExp(r'\b[a-z]{1,4}-\d{1,4}\b');

  /// Ce qui trompe : matériel d'incendie, absence de flamme.
  static final _noise = RegExp(r"pompes? d.incendie|extincteurs?|fire extinguisher|fire blanket|fire pump|مطفاه (?:ال)?حريق|(?:aucune?|sans|pas de) flammes?(?: visibles?)?|(?:no|without) (?:visible |any )?(?:flames?|fire)\b|signs? of fire|fire hazard|fire (?:department|brigade|drill)|risques? (?:d.|de )(?:incendie|feu)|odeur de cable brule|pas de source d.ignition(?: a proximite)?|detecteurs? de fumee");
  /// « Pas de blessé » n’est pas un accident.
  static final _noInjury = RegExp(r"(?:pas de|aucune?|sans|zero) (?:personne )?bless\w*|personne (?:n.(?:est|a ete) )?(?:bless|touche)\w*|no(?:body| ?one)? (?:was |is )?(?:hurt|injur\w*)|لا توجد اصابات|حد ما تضرب|ما صارلو شي");
  static final _near = RegExp(r"presque accident|presque (?:touche|heurte|percute|tombe|ecrase)|failli|frole|(?:evite )?de (?:peu|justesse)|close call|narrow escape|could have (?:hit|hurt|kill|injur)\w*|aurai(?:t|ent) pu (?:\w+ )?(?:bless|touch|tomb|tuer|heurt|ecras)\w*|near.?miss|almost|nearly|right where|كاد|تعثر");
  static final _dropped = RegExp(r"(?:elingue|cle|tube|tuyau|charge|outil|objet|piece|palette|pallet|load|tool|pipe|wrench)\b.{0,40}(?:tombe|lache|fell|slipped|dropped)");
  static final _spark = RegExp(r"electric shock|electrocut\w*|electris\w*|etincelles?|court.?circuit|short circuit|sparks?\b|شراره|صعق");
  static final _fire = RegExp(r"\bfeux?\b(?! (?:vert|rouge))|incendie\w*|flammes?|explos\w*|\bfire\b|flames?|burning|حريق|النار|نيران|انفجار|لهب");
  static final _ignition = RegExp(r"(?:\bfume\b|fumait|cigarette|smoking|soud\w+|weld\w+|يلحم|يتكيف).{0,60}(?:citerne|gaz|gas\b|hydrocarbure|essence|fuel|الغاز)");
  static final _smoke = RegExp(r"fumees?|smoke|دخان");
  static final _slipped = RegExp(r"(?:a|ont|est|sont) (?:glisse|tombe|chute|derape|trebuche)\w*|\bchute de\b|\bfell\b|slipped|tripped|slip and fall|سقط|انزلق|زلق|طاح");
  static final _electric = RegExp(r"\bcables?\b(?! (?:de la grue|de levage|d.acier|metallique))|denude\w*|armoires? electrique|tableaux? electrique|rallonge|prises? electrique|\belectri\w+|live (?:cable|wire)|exposed wir\w*|\bwires?\b|wiring|اسلاك|كابل|كهرب\w*");
  static final _spill = RegExp(r"\btaches? d|trainees? de|se vider|deverse\w*|renverse\w*|repandu\w*|spill\w*|انسكاب|انسكب|quelques gouttes|lache du (?:brut|petrole|gasoil)");
  static final _leak = RegExp(r"fuites?|s.echapp\w*|escaping|\bfuit\b|suint\w*|goutte|leak\w*|dripping|weep|hissing|odeur de gaz|gas smell|smell of gas|\bh2s\b|تسرب|يقطر|تسيل|يسيل|فويت|ريحه الغاز");
  static final _puddle = RegExp(r"flaques?|\btaches?\b|puddle|nappe|برك|بقعه");
  static final _height = RegExp(r"harnais|harness|\btrou\b|\bvoid\b|\bhole\b|open hatch|unguarded|vide non protege|garde.?corps|guard.?rail|handrail|trappe|en hauteur|at height|echelle|ladder|echafaudage|scaffold\w*|vide non protege|حزام|سقاله|ارتفاع");
  /// Équipement de protection absent ou abîmé. Le harnais n’y est pas : sans lui, c’est un risque de chute.
  static final _ppe = RegExp(r"\b(?:sans|\w{7,}ans|ni|pas (?:de|d.)|n.a pas (?:de|d.|son|ses|mis)|manque (?:de|d.)|ne (?:porte|met|porta)(?:nt)? (?:pas|ni)(?: de| d.| son| ses| leurs?)?)\s*(?:\w+ ){0,2}?(?:casques?|gilets?|lunettes|gants?|chaussures? de securite|bottes de securite|masques?|ecran facial|protections? auditives?|epi|equipements? de protection)\b|casques? (?:fissure|casse|abime|fendu)\w*|\b(?:casques?|gilets?|lunettes|gants?|masques?) (?:\w+ ){0,3}manque(?:nt)?\b|\b(?:without|no|not wearing|missing|not using|instead of) (?:\w+ ){0,2}?(?:hard ?hats?|helmets?|vests?|goggles|gloves|safety (?:shoes|boots|glasses|helmets?)|eye protection|face shield|ear protection|ppe|protective equipment)\b|(?:بدون|بلا|دون|لا يرتدي|لا يرتدون|ما لابسش|موش لابس)\s+(?:و\s*)?(?:ال)?(?:خوذه|خوذات|قفازات|ستره|نظارات|حذاء السلامه|احذيه السلامه|معدات الوقايه|كاسك|كاسكات|جيلي|لينات|لونات|ڨوندوات|قوندوات|ڨون)");
  /// « Fumée sans flamme » n’est pas un feu.
  static final _noFlame = RegExp(r"(?:sans|aucune?|pas de) flammes?|(?:no|without) (?:visible |any )?(?:flames?|fire)\b|بدون لهب|دون لهب|بدون نيران|بدون نار|لا يوجد حريق");
  static final _board = RegExp(r"electrical (?:cabinet|panel|socket|box)|(?:armoire|tableau|coffret)x?s? electrique|خزانه كهرب");
  static final _dead = RegExp(r"explos\w*|انفجار|bless\w* graves?|graves? bless|\bmorts?\b|deced\w*|\bdead\b|\bdied\b|fatal|inconscient\w*|unconscious|hospital|hopital|helicopter\w*|a la tete|hit (?:his|her) head|وفاه|مستشفي");
  static final _toxic = RegExp(r"\bh2s\b");
  static final _gas = RegExp(r"\bgaz\b|\bgas\b|\blel\b|غاز");
  static final _minor = RegExp(r"entorse|cheville|poignet|egratign\w*|mal (?:au|a la)|sprain\w*|ankle|wrist|bruise\w*|كاحل|ركبت|ساقو|infirmerie");
  static final _lifting = RegExp(r"levage|\bgrues?\b|charge suspendue|suspendue|lifting|crane|pipe handling|drilling|echafaudage|scaffold\w*|رافعه|رفع|غرو|الباسريل|في الحفر");
  static final _calm = RegExp(r"salle de repos|\bbureau\b|visitor|office|sneakers");
  static final _small = RegExp(r"petites?|quelques gouttes|goutte|small|minor|few drops|صغير|شويه|القطره");
  static final _large = RegExp(r"cent(?:s|aines?)? (?:de )?litres|\bmille\b|grande quantite|large (?:amount|quantity)|a la mer|into the sea|كميه كبيره|vers le sable|fissuree");
  static final _oil = RegExp(r"huile|gasoil|diesel|\boil\b|زيت|\beau\b|water");
  static final _crude = RegExp(r"\bbrut\b|crude|النفط الخام");
  static final _storage = RegExp(r"citerne|reservoir|\bbacs?\b|tanker|\btanks?\b|separateur|خزان");
  static final _temporary = RegExp(r"rallonge|provisoire|gaine|extension cord|temporary");
  static final _high10 = RegExp(r"\b(?:1[0-9]|[2-9][0-9]) ?(?:m\b|metres)|dix metres|عشره امتار");
}
