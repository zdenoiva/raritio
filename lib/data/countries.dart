class CountryOption {
  const CountryOption(this.code, this.name);

  final String code;
  final String name;
}

/// A compact country list is enough for discovery; users can change it later.
const List<CountryOption> countryOptions = [
  CountryOption('SK', 'Slovensko'),
  CountryOption('CZ', 'Česko'),
  CountryOption('PL', 'Poľsko'),
  CountryOption('HU', 'Maďarsko'),
  CountryOption('AT', 'Rakúsko'),
  CountryOption('DE', 'Nemecko'),
  CountryOption('UA', 'Ukrajina'),
  CountryOption('HR', 'Chorvátsko'),
  CountryOption('SI', 'Slovinsko'),
  CountryOption('RO', 'Rumunsko'),
  CountryOption('BG', 'Bulharsko'),
  CountryOption('RS', 'Srbsko'),
  CountryOption('IT', 'Taliansko'),
  CountryOption('FR', 'Francúzsko'),
  CountryOption('ES', 'Španielsko'),
  CountryOption('PT', 'Portugalsko'),
  CountryOption('NL', 'Holandsko'),
  CountryOption('BE', 'Belgicko'),
  CountryOption('CH', 'Švajčiarsko'),
  CountryOption('GB', 'Veľká Británia'),
  CountryOption('IE', 'Írsko'),
  CountryOption('SE', 'Švédsko'),
  CountryOption('NO', 'Nórsko'),
  CountryOption('FI', 'Fínsko'),
  CountryOption('DK', 'Dánsko'),
  CountryOption('GR', 'Grécko'),
  CountryOption('TR', 'Turecko'),
  CountryOption('US', 'Spojené štáty'),
  CountryOption('CA', 'Kanada'),
  CountryOption('BR', 'Brazília'),
  CountryOption('MX', 'Mexiko'),
  CountryOption('AR', 'Argentína'),
  CountryOption('CL', 'Čile'),
  CountryOption('JP', 'Japonsko'),
  CountryOption('KR', 'Južná Kórea'),
  CountryOption('CN', 'Čína'),
  CountryOption('TW', 'Taiwan'),
  CountryOption('AU', 'Austrália'),
  CountryOption('NZ', 'Nový Zéland'),
  CountryOption('IN', 'India'),
  CountryOption('ZA', 'Južná Afrika'),
];

String countryName(String? code) {
  final value = (code ?? '').trim().toUpperCase();
  for (final country in countryOptions) {
    if (country.code == value) return country.name;
  }
  return value.isEmpty ? 'Neuvedené' : value;
}

String countryFlag(String? code) {
  final value = (code ?? '').trim().toUpperCase();
  if (value.length != 2) return '🌍';
  return String.fromCharCodes(value.codeUnits.map((unit) => unit + 0x1F1A5));
}
