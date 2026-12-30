import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:raritio/services/korean_card_service.dart';

Map<String, dynamic> _rowletRaw() {
  return <String, dynamic>{
    'name': '나몰빼미',
    'img': 'https://cards.image.pokemonkorea.co.kr/data/wmimages/SV/SV6a/SV6a_003.png',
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
    'img': 'https://cards.image.pokemonkorea.co.kr/data/wmimages/SV/SV6a/SV6a_059.png',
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
    final results = await service.search('나몰빼미 003/064', setCode: 'SV6A');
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
    expect(await service.search('나몰빼미 999/999', setCode: 'SV6a'), isEmpty);
    expect(await service.search('나몰빼미', setCode: 'SV6a'), isEmpty);
  });

  test('parses official Korean card site search response', () {
    final hits = parseKoreanSiteSearchResponse(
      jsonEncode(<String, dynamic>{
        'status': true,
        'count': 30,
        'limit': 1,
        'result': <String, dynamic>{
          '1': <String, dynamic>{
            'CardNum': 'BS2024011003',
            'feature_image': 'wmimages/SV/SV6a/SV6a_003.png?w=400&v=1',
          },
          '2': <String, dynamic>{
            'CardNum': 'ST2017001003',
            'feature_image': 'wmimages/S/SMA/SMA_003.png?w=400',
          },
          '3': <String, dynamic>{
            'CardNum': 'BS2024019163m',
            'feature_image': 'wmimages/SV/SV8a/SV8a_163_m.png?w=400',
          },
        },
      }),
    );
    expect(hits, hasLength(3));
    expect(hits[0].folder, 'SV6a');
    expect(hits[0].number, '003');
    expect(hits[0].cardNum, 'BS2024011003');
    expect(hits[1].folder, 'SMA');
    expect(hits[2].folder, 'SV8a');
    expect(hits[2].number, '163');
    expect(parseKoreanSiteSearchResponse('not json'), isEmpty);
  });

  test(
    'finds a Korean card by name + number when OCR misreads set code',
    () async {
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add('${request.method} ${request.url.path}');
        if (request.method == 'GET' &&
            request.url.path.endsWith('/SV6a/003.json')) {
          return http.Response(
            jsonEncode(_rowletRaw()),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/v2/ajax2_dev2')) {
          final fields = Uri.splitQueryString(request.body);
          expect(fields['action'], 'search_text_cards');
          if (fields['search_text'] == '나몰빼미') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': true,
                'count': 30,
                'limit': 1,
                'result': <String, dynamic>{
                  '1': <String, dynamic>{
                    'CardNum': 'MP000000103',
                    'feature_image': 'wmimages/MEGA/M-P/M-P_076.png?w=400',
                  },
                  '2': <String, dynamic>{
                    'CardNum': 'ST2017001003',
                    'feature_image': 'wmimages/S/SMA/SMA_003.png?w=400',
                  },
                  '3': <String, dynamic>{
                    'CardNum': 'BS2024011003',
                    'feature_image': 'wmimages/SV/SV6a/SV6a_003.png?w=400',
                  },
                },
              }),
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
        }
        return http.Response('', 404);
      });
      final service = KoreanCardService(client: client);
      // RapidOCR/Latin OCR read the set code as "5y6a"; direct lookup fails.
      final results = await service.search('나몰빼미 003/064', setCode: '5Y6A');
      expect(results, hasLength(1));
      expect(results.first['name'], '나몰빼미');
      expect(results.first['language'], 'ko');
      expect(requested, contains('POST /v2/ajax2_dev2'));
      expect(
        requested.last,
        'GET /type-null/PTCG-database/main/data_ko/SV6a/003.json',
      );
    },
  );

  test(
    'finds a Korean trainer card when OCR missed the set code entirely',
    () async {
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/SV6a/059.json')) {
          return http.Response(
            jsonEncode(_trainerRaw()),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/v2/ajax2_dev2')) {
          final fields = Uri.splitQueryString(request.body);
          if (fields['search_text'] == '도희의 비기') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': true,
                'count': 7,
                'limit': 1,
                'result': <String, dynamic>{
                  '1': <String, dynamic>{
                    'CardNum': 'BS2026001698',
                    'feature_image': 'wmimages/MEGA/MC/MC_698.png?w=400',
                  },
                  '2': <String, dynamic>{
                    'CardNum': 'BS2024011059',
                    'feature_image': 'wmimages/SV/SV6a/SV6a_059.png?w=400',
                  },
                },
              }),
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
        }
        return http.Response('', 404);
      });
      final service = KoreanCardService(client: client);
      final results = await service.search('도희의 비기 059/064U');
      expect(results, hasLength(1));
      expect(results.first['name'], '도희의 비기');
      expect(results.first['language'], 'ko');
    },
  );

  test('extracts the Korean card name from OCR query', () {
    expect(extractKoreanCardName('나몰빼미 003/064'), '나몰빼미');
    expect(extractKoreanCardName('도희의 비기 059/064U'), '도희의 비기');
    expect(extractKoreanCardName('SV6a003/064'), '');
  });

  Map<String, dynamic> slitherRaw() {
    return <String, dynamic>{
      'name': '땅을기는날개',
      'img': 'https://cards.image.pokemonkorea.co.kr/data/wmimages/SV/SV6a/SV6a_026.png',
      'card_type': 'Pokémon',
      'ko_id': 'BS2024011026',
      'set_name': 'SV6a',
      'set_full_name': '스칼렛&바이올렛 강화 확장팩 「나이트원더러」',
      'number': '026',
      'set_total': '064',
      'rarity': 'U',
      'author': <String>['Shinji Kanda'],
      'stage': '기본',
      'hp': 140,
      'types': <String>['Fighting'],
    };
  }

  test(
    'finds card when OCR glues stage label and misses the set code',
    () async {
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add('${request.method} ${request.url.path}');
        if (request.method == 'GET' &&
            request.url.path.endsWith('/SV6a/026.json')) {
          return http.Response(
            jsonEncode(slitherRaw()),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/v2/ajax2_dev2')) {
          final fields = Uri.splitQueryString(request.body);
          final text = fields['search_text'] ?? '';
          if (text == '기본 땅을기는날개') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': true,
                'count': 0,
                'limit': 1,
                'result': <String, dynamic>{},
              }),
              200,
            );
          }
          if (text == '땅을기는날개') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': true,
                'count': 2,
                'limit': 1,
                'result': <String, dynamic>{
                  '1': <String, dynamic>{
                    'CardNum': 'BS2024011026',
                    'feature_image': 'wmimages/SV/SV6a/SV6a_026.png?w=400',
                  },
                },
              }),
              200,
            );
          }
        }
        return http.Response('', 404);
      });
      final service = KoreanCardService(client: client);
      final results = await service.search('기본 땅을기는날개 026/064');
      expect(results, hasLength(1));
      expect(results.first['name'], '땅을기는날개');
      expect(results.first['number'], '026/064');
      expect(results.first['setId'], 'SV6a');
      expect(
        requested.any((line) => line.contains('POST /v2/ajax2_dev2')),
        isTrue,
      );
    },
  );

  test(
    'name-only Korean lookup verifies exact name and skips unrelated hits',
    () async {
      final client = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/SV6a/026.json')) {
          return http.Response(
            jsonEncode(slitherRaw()),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'GET' &&
            request.url.path.endsWith('/MC_423.json')) {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'name': '다른 포켓몬',
              'set_name': 'MC',
              'number': '423',
              'set_total': '500',
              'ko_id': 'BS2026001423',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/v2/ajax2_dev2')) {
          final fields = Uri.splitQueryString(request.body);
          if (fields['search_text'] == '땅을기는날개') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'status': true,
                'count': 2,
                'limit': 1,
                'result': <String, dynamic>{
                  '1': <String, dynamic>{
                    'CardNum': 'BS2026001423',
                    'feature_image': 'wmimages/MEGA/MC/MC_423.png?w=400',
                  },
                  '2': <String, dynamic>{
                    'CardNum': 'BS2024011026',
                    'feature_image': 'wmimages/SV/SV6a/SV6a_026.png?w=400',
                  },
                },
              }),
              200,
            );
          }
        }
        return http.Response('', 404);
      });
      final service = KoreanCardService(client: client);
      final results = await service.search('땅을기는날개');
      expect(results, hasLength(1));
      expect(results.first['name'], '땅을기는날개');
      expect(results.first['setId'], 'SV6a');
    },
  );
}
