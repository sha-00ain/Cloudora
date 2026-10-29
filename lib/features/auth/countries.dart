/// A small convenience list for the country-code picker. The code field is
/// always editable, so any valid country calling code can be typed.
/// Names are shown in English.
class Country {
  const Country(this.name, this.dialCode);

  final String name;
  final String dialCode;
}

const List<Country> kCountries = <Country>[
  Country('Australia', '61'),
  Country('Bangladesh', '880'),
  Country('Brazil', '55'),
  Country('Canada', '1'),
  Country('France', '33'),
  Country('Germany', '49'),
  Country('India', '91'),
  Country('Indonesia', '62'),
  Country('Japan', '81'),
  Country('Malaysia', '60'),
  Country('Nepal', '977'),
  Country('Pakistan', '92'),
  Country('Russia', '7'),
  Country('Saudi Arabia', '966'),
  Country('Singapore', '65'),
  Country('Sri Lanka', '94'),
  Country('Turkey', '90'),
  Country('United Arab Emirates', '971'),
  Country('United Kingdom', '44'),
  Country('United States', '1'),
];
