/// Datenbank für DTC-Klartext-Beschreibungen.
///
/// Enthält die häufigsten OBD2-Fehlercodes (P0xxx) mit
/// kurzer technischen Beschreibung und laienverständlicher Erklärung.
///
/// Die Beschreibungen sind absichtlich neutral formuliert — keine
/// Diagnosen, keine Handlungsanweisungen (Legal D19/D22).
class DtcDatabase {
  DtcDatabase._();

  /// Kurze technische Beschreibung für einen DTC-Code.
  ///
  /// Gibt `null` zurück wenn der Code nicht bekannt ist.
  static String? getDescription(String code) => _descriptions[code.toUpperCase()];

  /// Laienverständliche Erklärung für einen DTC-Code.
  ///
  /// Gibt `null` zurück wenn der Code nicht bekannt ist.
  static String? getExplanation(String code) => _explanations[code.toUpperCase()];

  /// Gibt `true` zurück wenn für den Code eine Beschreibung existiert.
  static bool isKnown(String code) => _descriptions.containsKey(code.toUpperCase());

  /// SAE-standardisierte DTC-Beschreibungen (technisch).
  ///
  /// Quelle: SAE J2012 / ISO 15031-6.
  /// Fokus auf die ~80 häufigsten Codes bei TÜV-Prüfung / Gebrauchtwagenkauf.
  static const _descriptions = <String, String>{
    'P0010': 'Nockenwellen-Verstellsystem A, Bank 1',
    'P0011': 'Nockenwellen-Verstellung A — zu früh / Systemleistung Bank 1',
    'P0012': 'Nockenwellen-Verstellung A — zu spät Bank 1',
    'P0013': 'Nockenwellen-Verstellsystem B, Bank 1',
    'P0014': 'Nockenwellen-Verstellung B — zu früh / Systemleistung Bank 1',
    'P0016': 'Kurbelwellen-/Nockenwellenposition — Korrelation Bank 1 A',
    'P0020': 'Nockenwellen-Verstellsystem A, Bank 2',
    'P0030': 'Lambdasonde (HO2S) Heizung Bank 1 Sensor 1',
    'P0036': 'Lambdasonde (HO2S) Heizung Bank 1 Sensor 2',
    'P0068': 'MAP/MAF — Drosselklappenposition Korrelation',
    'P0100': 'Luftmassenmesser (MAF) — Fehlfunktion',
    'P0101': 'Luftmassenmesser (MAF) — Bereich/Leistung',
    'P0102': 'Luftmassenmesser (MAF) — Eingabe zu niedrig',
    'P0103': 'Luftmassenmesser (MAF) — Eingabe zu hoch',
    'P0106': 'Saugrohrdrucksensor (MAP) — Bereich/Leistung',
    'P0107': 'Saugrohrdrucksensor (MAP) — Eingabe zu niedrig',
    'P0110': 'Ansauglufttemperatur — Fehlfunktion',
    'P0111': 'Ansauglufttemperatur — Bereich/Leistung',
    'P0112': 'Ansauglufttemperatur — Eingabe zu niedrig',
    'P0113': 'Ansauglufttemperatur — Eingabe zu hoch',
    'P0115': 'Kühlmitteltemperatur — Fehlfunktion',
    'P0116': 'Kühlmitteltemperatur — Bereich/Leistung',
    'P0117': 'Kühlmitteltemperatur — Eingabe zu niedrig',
    'P0118': 'Kühlmitteltemperatur — Eingabe zu hoch',
    'P0120': 'Drosselklappen-Position A — Fehlfunktion',
    'P0121': 'Drosselklappen-Position A — Bereich/Leistung',
    'P0122': 'Drosselklappen-Position A — Eingabe zu niedrig',
    'P0123': 'Drosselklappen-Position A — Eingabe zu hoch',
    'P0128': 'Kühlmittel-Thermostat — unter Regeltemperatur',
    'P0130': 'Lambdasonde Bank 1 Sensor 1 — Fehlfunktion',
    'P0131': 'Lambdasonde Bank 1 Sensor 1 — Spannung zu niedrig',
    'P0132': 'Lambdasonde Bank 1 Sensor 1 — Spannung zu hoch',
    'P0133': 'Lambdasonde Bank 1 Sensor 1 — langsame Reaktion',
    'P0134': 'Lambdasonde Bank 1 Sensor 1 — keine Aktivität',
    'P0135': 'Lambdasonde Bank 1 Sensor 1 — Heizung',
    'P0136': 'Lambdasonde Bank 1 Sensor 2 — Fehlfunktion',
    'P0137': 'Lambdasonde Bank 1 Sensor 2 — Spannung zu niedrig',
    'P0138': 'Lambdasonde Bank 1 Sensor 2 — Spannung zu hoch',
    'P0140': 'Lambdasonde Bank 1 Sensor 2 — keine Aktivität',
    'P0141': 'Lambdasonde Bank 1 Sensor 2 — Heizung',
    'P0150': 'Lambdasonde Bank 2 Sensor 1 — Fehlfunktion',
    'P0151': 'Lambdasonde Bank 2 Sensor 1 — Spannung zu niedrig',
    'P0152': 'Lambdasonde Bank 2 Sensor 1 — Spannung zu hoch',
    'P0153': 'Lambdasonde Bank 2 Sensor 1 — langsame Reaktion',
    'P0154': 'Lambdasonde Bank 2 Sensor 1 — keine Aktivität',
    'P0155': 'Lambdasonde Bank 2 Sensor 1 — Heizung',
    'P0171': 'Gemisch zu mager — Bank 1',
    'P0172': 'Gemisch zu fett — Bank 1',
    'P0174': 'Gemisch zu mager — Bank 2',
    'P0175': 'Gemisch zu fett — Bank 2',

    'P0300': 'Zufällige/Mehrfach-Fehlzündungen erkannt',
    'P0301': 'Fehlzündung erkannt — Zylinder 1',
    'P0302': 'Fehlzündung erkannt — Zylinder 2',
    'P0303': 'Fehlzündung erkannt — Zylinder 3',
    'P0304': 'Fehlzündung erkannt — Zylinder 4',
    'P0305': 'Fehlzündung erkannt — Zylinder 5',
    'P0306': 'Fehlzündung erkannt — Zylinder 6',
    'P0325': 'Klopfsensor 1 — Fehlfunktion Bank 1',
    'P0327': 'Klopfsensor 1 — Eingabe zu niedrig Bank 1',
    'P0328': 'Klopfsensor 1 — Eingabe zu hoch Bank 1',
    'P0335': 'Kurbelwellensensor A — Fehlfunktion',
    'P0336': 'Kurbelwellensensor A — Bereich/Leistung',
    'P0340': 'Nockenwellensensor A — Fehlfunktion Bank 1',
    'P0341': 'Nockenwellensensor A — Bereich/Leistung Bank 1',

    'P0400': 'Abgasrückführung (AGR) — Durchfluss',
    'P0401': 'Abgasrückführung (AGR) — zu geringer Durchfluss',
    'P0402': 'Abgasrückführung (AGR) — zu hoher Durchfluss',
    'P0410': 'Sekundärluftsystem — Fehlfunktion',
    'P0411': 'Sekundärluftsystem — falscher Durchfluss',
    'P0420': 'Katalysator — Wirkungsgrad unter Schwellenwert Bank 1',
    'P0421': 'Katalysator — Aufwärmleistung unter Schwellenwert Bank 1',
    'P0430': 'Katalysator — Wirkungsgrad unter Schwellenwert Bank 2',
    'P0440': 'Verdunstungssystem (EVAP) — Fehlfunktion',
    'P0441': 'Verdunstungssystem (EVAP) — falscher Spüldurchfluss',
    'P0442': 'Verdunstungssystem (EVAP) — kleine Undichtigkeit',
    'P0443': 'Verdunstungssystem (EVAP) — Spülventil',
    'P0446': 'Verdunstungssystem (EVAP) — Entlüftung',
    'P0455': 'Verdunstungssystem (EVAP) — große Undichtigkeit',
    'P0456': 'Verdunstungssystem (EVAP) — sehr kleine Undichtigkeit',

    'P0500': 'Geschwindigkeitssensor — Fehlfunktion',
    'P0505': 'Leerlaufregler — Fehlfunktion',
    'P0507': 'Leerlaufdrehzahl — zu hoch',

    'P0600': 'CAN-Bus — Fehlfunktion',
    'P0601': 'Steuergerät (ECM/PCM) — Speicherprüfsumme',
    'P0604': 'Steuergerät (ECM/PCM) — RAM-Fehler',

    'P0700': 'Getriebesteuerung — Fehlfunktion',
    'P0715': 'Turbinendrehzahlsensor — Fehlfunktion',
    'P0720': 'Abtriebsdrehzahlsensor — Fehlfunktion',
    'P0730': 'Falsches Übersetzungsverhältnis',
    'P0741': 'Drehmomentwandler-Kupplung — Leistung / festsitzend aus',

    'P2002': 'Partikelfilter (DPF) — Wirkungsgrad unter Schwellenwert Bank 1',
    'P2004': 'Saugrohr-Klappensteuerung — festsitzend offen Bank 1',
    'P200A': 'Saugrohr-Klappensteuerung — Position nicht gelernt Bank 1',
    'P2100': 'Drosselklappenmotor — Unterbrechung',
    'P2101': 'Drosselklappenmotor — Bereich/Leistung',
    'P2122': 'Fahrpedalsensor D — Eingabe zu niedrig',
    'P2123': 'Fahrpedalsensor D — Eingabe zu hoch',
    'P2187': 'Gemisch zu mager bei Leerlauf — Bank 1',
    'P2188': 'Gemisch zu fett bei Leerlauf — Bank 1',
    'P2195': 'Lambdasonde — Signal steckt mager Bank 1 Sensor 1',
    'P2196': 'Lambdasonde — Signal steckt fett Bank 1 Sensor 1',
    'P2279': 'Ansaugsystem — Undichtigkeit',

    'P2400': 'Verdunstungssystem (EVAP) — Leckage-Pumpe',
    'P2401': 'Verdunstungssystem (EVAP) — Leckage-Pumpe niedrig',
    'P2402': 'Verdunstungssystem (EVAP) — Leckage-Pumpe hoch',
    'P2463': 'Partikelfilter (DPF) — Rußbeladung',
  };

  /// Laienverständliche Erklärung des Fehlerbereichs.
  ///
  /// Bewusst vereinfacht, keine technische Tiefe.
  /// Neutral formuliert: "Es wurde X festgestellt" statt "X ist kaputt".
  static const _explanations = <String, String>{
    'P0010': 'Betrifft die variable Ventilsteuerung des Motors.',
    'P0011': 'Betrifft die variable Ventilsteuerung des Motors.',
    'P0012': 'Betrifft die variable Ventilsteuerung des Motors.',
    'P0013': 'Betrifft die variable Ventilsteuerung des Motors.',
    'P0014': 'Betrifft die variable Ventilsteuerung des Motors.',
    'P0016': 'Kurbelwelle und Nockenwelle arbeiten nicht synchron.',
    'P0020': 'Betrifft die variable Ventilsteuerung des Motors.',
    'P0030': 'Der Katalysator-Sensor wird nicht richtig aufgeheizt.',
    'P0036': 'Der Katalysator-Sensor wird nicht richtig aufgeheizt.',
    'P0068': 'Drosselklappe und Luftmengenmesser liefern widersprüchliche Werte.',
    'P0100': 'Der Sensor für die Luftmenge funktioniert nicht korrekt.',
    'P0101': 'Der Sensor für die Luftmenge liefert unplausible Werte.',
    'P0102': 'Der Sensor für die Luftmenge liefert zu niedrige Werte.',
    'P0103': 'Der Sensor für die Luftmenge liefert zu hohe Werte.',
    'P0106': 'Der Drucksensor im Ansaugtrakt liefert unplausible Werte.',
    'P0107': 'Der Drucksensor im Ansaugtrakt liefert zu niedrige Werte.',
    'P0110': 'Der Temperatursensor für die Ansaugluft funktioniert nicht.',
    'P0111': 'Der Temperatursensor für die Ansaugluft liefert unplausible Werte.',
    'P0112': 'Gemessene Ansauglufttemperatur erscheint zu niedrig.',
    'P0113': 'Gemessene Ansauglufttemperatur erscheint zu hoch.',
    'P0115': 'Der Kühlmitteltemperatursensor funktioniert nicht korrekt.',
    'P0116': 'Der Kühlmitteltemperatursensor liefert unplausible Werte.',
    'P0117': 'Gemessene Kühlmitteltemperatur erscheint zu niedrig.',
    'P0118': 'Gemessene Kühlmitteltemperatur erscheint zu hoch.',
    'P0120': 'Der Drosselklappensensor funktioniert nicht korrekt.',
    'P0121': 'Der Drosselklappensensor liefert unplausible Werte.',
    'P0122': 'Der Drosselklappensensor liefert zu niedrige Werte.',
    'P0123': 'Der Drosselklappensensor liefert zu hohe Werte.',
    'P0128': 'Der Motor erreicht seine Betriebstemperatur nicht schnell genug — möglicherweise Thermostat.',
    'P0130': 'Der Abgassensor (Lambdasonde) liefert fehlerhafte Werte.',
    'P0131': 'Der Abgassensor (Lambdasonde) liefert zu niedrige Spannung.',
    'P0132': 'Der Abgassensor (Lambdasonde) liefert zu hohe Spannung.',
    'P0133': 'Der Abgassensor (Lambdasonde) reagiert zu langsam.',
    'P0134': 'Der Abgassensor (Lambdasonde) zeigt keine Aktivität.',
    'P0135': 'Die Heizung des Abgassensors funktioniert nicht korrekt.',
    'P0136': 'Der zweite Abgassensor liefert fehlerhafte Werte.',
    'P0137': 'Der zweite Abgassensor misst zu niedrige Spannung.',
    'P0138': 'Der zweite Abgassensor misst zu hohe Spannung.',
    'P0140': 'Der zweite Abgassensor zeigt keine Aktivität.',
    'P0141': 'Die Heizung des zweiten Abgassensors funktioniert nicht.',
    'P0150': 'Der Abgassensor auf der zweiten Zylinderreihe funktioniert nicht.',
    'P0151': 'Der Abgassensor auf der zweiten Zylinderreihe misst zu niedrig.',
    'P0152': 'Der Abgassensor auf der zweiten Zylinderreihe misst zu hoch.',
    'P0153': 'Der Abgassensor auf der zweiten Zylinderreihe reagiert zu langsam.',
    'P0154': 'Der Abgassensor auf der zweiten Zylinderreihe zeigt keine Aktivität.',
    'P0155': 'Die Heizung des Abgassensors auf der zweiten Zylinderreihe funktioniert nicht.',
    'P0171': 'Das Kraftstoff-Luft-Gemisch ist zu mager (zu viel Luft). Mögliche Ursache: Undichtigkeit oder Sensorfehler.',
    'P0172': 'Das Kraftstoff-Luft-Gemisch ist zu fett (zu viel Kraftstoff).',
    'P0174': 'Das Kraftstoff-Luft-Gemisch ist zu mager auf der zweiten Zylinderreihe.',
    'P0175': 'Das Kraftstoff-Luft-Gemisch ist zu fett auf der zweiten Zylinderreihe.',

    'P0300': 'In mehreren Zylindern werden Fehlzündungen erkannt — Motor läuft unrund.',
    'P0301': 'In Zylinder 1 werden Fehlzündungen erkannt — Motor läuft möglicherweise unrund.',
    'P0302': 'In Zylinder 2 werden Fehlzündungen erkannt.',
    'P0303': 'In Zylinder 3 werden Fehlzündungen erkannt.',
    'P0304': 'In Zylinder 4 werden Fehlzündungen erkannt.',
    'P0305': 'In Zylinder 5 werden Fehlzündungen erkannt.',
    'P0306': 'In Zylinder 6 werden Fehlzündungen erkannt.',
    'P0325': 'Der Klopfsensor funktioniert nicht korrekt.',
    'P0327': 'Der Klopfsensor meldet zu niedrige Werte.',
    'P0328': 'Der Klopfsensor meldet zu hohe Werte.',
    'P0335': 'Der Kurbelwellensensor funktioniert nicht — Motor kann absterben.',
    'P0336': 'Der Kurbelwellensensor liefert unplausible Signale.',
    'P0340': 'Der Nockenwellensensor funktioniert nicht.',
    'P0341': 'Der Nockenwellensensor liefert unplausible Signale.',

    'P0400': 'Die Abgasrückführung (AGR) funktioniert nicht korrekt.',
    'P0401': 'Die Abgasrückführung lässt zu wenig Abgas zurück.',
    'P0402': 'Die Abgasrückführung lässt zu viel Abgas zurück.',
    'P0410': 'Das Sekundärluftsystem zum Aufheizen des Katalysators funktioniert nicht.',
    'P0411': 'Das Sekundärluftsystem liefert nicht die richtige Luftmenge.',
    'P0420': 'Der Katalysator arbeitet nicht effizient genug — TÜV-relevant für Abgaswerte.',
    'P0421': 'Der Katalysator wird nicht schnell genug warm.',
    'P0430': 'Der Katalysator auf der zweiten Bank arbeitet nicht effizient genug.',
    'P0440': 'Das System zur Tankentlüftung funktioniert nicht korrekt.',
    'P0441': 'Die Tankentlüftung fördert nicht die richtige Menge.',
    'P0442': 'Kleine Undichtigkeit im Tankentlüftungssystem festgestellt.',
    'P0443': 'Das Spülventil der Tankentlüftung funktioniert nicht.',
    'P0446': 'Die Entlüftung des Tanksystems ist gestört.',
    'P0455': 'Große Undichtigkeit im Tankentlüftungssystem festgestellt.',
    'P0456': 'Sehr kleine Undichtigkeit im Tankentlüftungssystem festgestellt.',

    'P0500': 'Der Geschwindigkeitssensor liefert kein Signal.',
    'P0505': 'Der Leerlaufregler funktioniert nicht korrekt.',
    'P0507': 'Die Leerlaufdrehzahl ist höher als erwartet.',

    'P0600': 'Kommunikationsfehler im Fahrzeug-Netzwerk (CAN-Bus).',
    'P0601': 'Interner Fehler im Motorsteuergerät — Prüfsumme falsch.',
    'P0604': 'Interner Speicherfehler im Motorsteuergerät.',

    'P0700': 'Allgemeine Störung in der Getriebesteuerung.',
    'P0715': 'Der Drehzahlsensor in der Getriebeingangswelle funktioniert nicht.',
    'P0720': 'Der Drehzahlsensor an der Getriebeausgangswelle funktioniert nicht.',
    'P0730': 'Das Getriebe schaltet nicht im richtigen Verhältnis.',
    'P0741': 'Die Drehmomentwandler-Kupplung arbeitet nicht korrekt.',

    'P2002': 'Der Partikelfilter (Rußfilter) ist nicht mehr effizient genug — TÜV-relevant.',
    'P2004': 'Die Klappen im Ansaugtrakt stehen fest.',
    'P200A': 'Die Klappen im Ansaugtrakt wurden nicht richtig angelernt.',
    'P2100': 'Der Drosselklappenmotor hat eine Unterbrechung.',
    'P2101': 'Der Drosselklappenmotor arbeitet nicht im Sollbereich.',
    'P2122': 'Der Fahrpedalsensor meldet zu niedrige Werte.',
    'P2123': 'Der Fahrpedalsensor meldet zu hohe Werte.',
    'P2187': 'Das Gemisch ist im Leerlauf zu mager.',
    'P2188': 'Das Gemisch ist im Leerlauf zu fett.',
    'P2195': 'Der Abgassensor zeigt dauerhaft magere Werte an.',
    'P2196': 'Der Abgassensor zeigt dauerhaft fette Werte an.',
    'P2279': 'Es wurde ein Luftleck im Ansaugsystem festgestellt.',

    'P2400': 'Die Prüfpumpe des Tankentlüftungssystems funktioniert nicht.',
    'P2401': 'Die Prüfpumpe des Tankentlüftungssystems — Durchfluss zu niedrig.',
    'P2402': 'Die Prüfpumpe des Tankentlüftungssystems — Durchfluss zu hoch.',
    'P2463': 'Der Partikelfilter hat einen hohen Rußstand — Regeneration nötig.',
  };

  /// Liefert eine generische Bereichsbeschreibung für unbekannte DTCs.
  ///
  /// Basiert auf dem SAE-Standard für die Code-Struktur:
  /// - P0xxx: SAE-standardisiert (Antrieb)
  /// - P1xxx: Hersteller-spezifisch (Antrieb)
  /// - P2xxx: SAE-standardisiert (Antrieb, erweitert)
  /// - P3xxx: SAE/Hersteller gemischt
  /// - Cxxxx: Karosserie/Fahrwerk
  /// - Bxxxx: Karosserie (Komfort)
  /// - Uxxxx: Netzwerk/Kommunikation
  static String getFallbackCategory(String code) {
    if (code.length < 2) return 'Unbekannter Code';

    final prefix = code[0].toUpperCase();
    final subChar = code.length > 1 ? code[1] : '0';

    return switch (prefix) {
      'P' => switch (subChar) {
          '0' => 'SAE-Standard Antriebsstrang',
          '1' => 'Herstellerspezifisch Antriebsstrang',
          '2' => 'SAE-Standard Antriebsstrang (erweitert)',
          '3' => 'Antriebsstrang (SAE/Hersteller)',
          _ => 'Antriebsstrang',
        },
      'C' => 'Fahrwerk / Fahrgestell',
      'B' => 'Karosserie / Komfortsteuerung',
      'U' => 'Netzwerk / Kommunikation',
      _ => 'Unbekannter Code-Typ',
    };
  }
}
