import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:raritio/services/korean_card_service.dart';

Map<String, dynamic> _rowletRaw() {
  return <String, dynamic>{
    'name': '나몰빼미',
    'img':
        'https://cards.image.pokemonkorea.co.kr/data/wmimages/SV/SV6a/SV6a_003.png',
    'card_type': 'Pokémon',
    'ko_id': 'BS2024011003',
    'set_name': 'SV6a',
    'set_full_name': '스칼렛&바이올렛 강화 확장팩 「나이트원더러」',
    'number': '003',
    'set_total': '064',
    'rarity': 'C',
    'author': <String>['Yoshimi Miyoshi'],
    'stage': '기본',
    'hp': 70,
    'types': <String>['Grass'],
    'regulation': 'H',
    'abilities': <Map<String, dynamic>>[
      <String, dynamic>{
        'name': '깃털 방어',
        'effect': '이 포켓몬은 상대의 기술 데미지를 받지 않는다.',
      },
    ],
    'attacks': <Map<String, dynamic>>[
      <String, dynamic>{
        'cost': <String>['Colorless'],
        'name': '더하기',
        'damage': null,
        'effect': '자신의 덱을 1장 뽑는다.',
      },
      <String, dynamic>{
        'cost': <String>['Grass'],
        'name': '나뭇잎',
        'damage': '10',
        'effect': '',
      },
    ],
    'weakness': <String, dynamic>{
      'type': <String>['Fire'],
      'value': '×2',
    },
    'resistance': <String, dynamic>{'type': <String>[], 'value': null},
    'retreat': 1,
  };
}

Map<String, dynamic> _trainerRaw() {
  return <String, dynamic>{
    'name': '도희의 비기',
    'img':
        'https://cards.image.pokemonkorea.co.kr/data/wmimages/SV/SV6a/SV6a_059.png',
    'card_type': '서포트',
    'ko_id': 'BS2024011059',
    'set_name': 'SV6a',
    'set_full_name': '스칼렛&바이올렛 강화 확장팩 「나이트원더러」',
    'number': '059',
    'set_total': '064',
    'rarity': 'U',
    'author': <String>['Taira Akitsu'],
    'regulation': 'H',
    'effect': '자신의 Dark 포켓몬을 2마리까지 선택해서 자신의 덱에서 기본 Dark 에너지를 붙인다.',
  };
}

void main() {
  test('maps a Korean Pokemon card to the WebView card shape', () {
    final card = koreanCardToCard(_rowletRaw());
    expect(card['id'], 'ko-BS2024011003');
    expect(card['name'], '나몰빼미');
    expect(card['game'], 'pokemon');
    expect(card['language'], 'ko');
    expect(card['source'], 'ptcg-kr');
    expect(card['set'], '나이트원더러');
    expect(card['setId'], 'SV6a');
    expect(card['number'], '003/064');
    expect(card['rarity'], 'C');
    expect(card['artist'], 'Yoshimi Miyoshi');
    expect(card['cardType'], 'pokemon');
    expect(card['detailsLoaded'], isTrue);
    expect(card['rulesLoaded'], isTrue);
    expect(
      card['imageUri'],
      'https://cards.image.pokemonkorea.co.kr/data/images/SV/SV6a/SV6a_003.png',
    );
    final rules = card['pokemonRules'] as Map<String, dynamic>;
    expect(rules['category'], 'Pokémon');
    expect(rules['stage'], '기본');
    expect(rules['hp'], '70');
    expect(rules['types'], ['Grass']);
    expect(rules['regulationMark'], 'H');
    expect(rules['retreat'], '1');
    expect((rules['abilities'] as List).first['name'], '깃털 방어');
    expect((rules['abilities'] as List).first['type'], 'Schopnosť');
    expect((rules['attacks'] as List).length, 2);
    expect((rules['attacks'] as List).first['name'], '더하기');
    expect((rules['attacks'] as List).last['damage'], '10');
    expect((rules['weaknesses'] as List).first['type'], 'Fire');
    expect((rules['weaknesses'] as List).first['value'], '×2');
  });

  test('maps a Korean supporter card', () {
    final card = koreanCardToCard(_trainerRaw());
    expect(card['cardType'], 'trainer');
    final rules = card['pokemonRules'] as Map<String, dynamic>;
    expect(rules['category'], 'Trainer');
    expect(rules['trainerType'], 'Supporter');
    expect(rules['effect'], contains('Dark 포켓몬'));
  });

  test('maps Korean energy cards', () {
    final card = koreanCardToCard(<String, dynamic>{
      'name': '기본 풀 에너지',
      'card_type': '기본 에너지',
      'set_name': 'SV6a',
      'set_full_name': '스칼렛&바이올렛 강화 확장팩 「나이트원더러」',
      'number': '001',
      'set_total': '064',
      'ko_id': 'BS2024011001',
      'img': 'https://cards.image.pokemonkorea.co.kr/data/wmimages/SV/SV6a/001.png',
    });
    expect(card['cardType'], 'energy');
    final rules = card['pokemonRules'] as Map<String, dynamic>;
    expect(rules['category'], 'Energy');
    expect(rules['energyType'], 'Basic');
  });

  test('parses Korean card name + set code + number', () {
    expect(extractKoreanSetCode('나몰빼미 SV6a 003/064'), 'SV6A');
    expect(extractKoreanNumber('나몰빼미 003/064'), '003');
    expect(extractKoreanNumber('#3'), '3');
  });

  test('set code folder candidates cover mixed-case Korean sets', () {
    expect(koreanSetFolderCandidates('SV6a').first, 'SV6a');
    expect(koreanSetFolderCandidates('SV6A'), contains('SV6a'));
    expect(koreanSetFolderCandidates('S10A'), contains('S10a'));
    expect(koreanSetFolderCandidates('XY1Y'), contains('xy1y'));
    expect(koreanSetFolderCandidates(''), isEmpty);
  });

  test('fetches a Korean card from the dataset by set and number', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.toString());
      if (request.url.path.endsWith('/SV6a/003.json')) {
        return http.Response(
          jsonEncode(_rowletRaw()),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('not found', 404);
    });
    final service = KoreanCardService(client: client);
    final results = await service.search(
      '나몰빼미 003/064',
      setCode: 'SV6A',
    );
    expect(results, hasLength(1));
    expect(results.first['name'], '나몰빼미');
    expect(results.first['language'], 'ko');
    expect(results.first['source'], 'ptcg-kr');
    expect(requested.length, 2);
    expect(requested.last, endsWith('/data_ko/SV6a/003.json'));
  });

  test('missing Korean card returns nothing', () async {
    final client = MockClient((request) async => http.Response('', 404));
    final service = KoreanCardService(client: client);
    expect(
      await service.search('나몰빼미 999/999', setCode: 'SV6a'),
      isEmpty,
    );
    expect(await service.search('나몰빼미', setCode: 'SV6a'), isEmpty);
  });
}
