import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/chinese_card_service.dart';

Map<String, dynamic> _card({
  required int id,
  required String code,
  required String name,
  required String number,
  String rarity = 'U',
  String image = 'img/1/0.png',
  int cardType = 1,
  String? trainerTypeText,
  String attribute = '2',
  List<Map<String, dynamic>> features = const [],
  List<Map<String, dynamic>> attacks = const [],
  String ruleText = '',
}) {
  return <String, dynamic>{
    'id': id,
    'name': name,
    'commodityCode': code,
    'image': image,
    'details': <String, dynamic>{
      'collectionNumber': number,
      'rarityText': rarity,
      'cardType': '$cardType',
      'cardTypeText': cardType == 2 ? '训练家' : '宝可梦',
      'evolveText': cardType == 1 ? '基础' : null,
      'trainerTypeText': ?trainerTypeText,
      'attribute': attribute,
      'hp': cardType == 1 ? 120 : null,
      'cardFeatureItemList': features,
      'abilityItemList': attacks,
      'ruleText': ruleText,
      'illustratorName': ['Artist'],
    },
  };
}

String _datasetJson() {
  return jsonEncode(<String, dynamic>{
    'dict': <String, dynamic>{},
    'collections': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 458,
        'commodityCode': 'CSV8C',
        'name': '补充包 璀璨诡幻',
        'salesDate': '2026-03-13',
        'cards': <Map<String, dynamic>>[
          _card(
            id: 17579,
            code: 'CSV8C',
            name: '公民馆',
            number: '202/207',
            cardType: 2,
            trainerTypeText: '竞技场',
            ruleText: '规则一|规则二',
            image: 'img/458/545.png',
          ),
          _card(
            id: 17498,
            code: 'CSV8C',
            name: '厄诡椪 础石面具ex',
            number: '121/207',
            rarity: 'RR',
            features: [
              {'featureName': '础石之姿', 'featureDesc': '不受到对手特性的伤害。'},
            ],
            attacks: [
              {
                'abilityName': '打爆',
                'abilityCost': '6,11,11',
                'abilityDamage': '140',
                'abilityText': '造成140点伤害。',
              },
            ],
            image: 'img/458/336.png',
          ),
          _card(
            id: 17643,
            code: 'CSV8C',
            name: '厄诡椪 础石面具ex',
            number: '121/207',
            rarity: 'RR★',
            image: 'img/458/400.png',
          ),
        ],
      },
      <String, dynamic>{
        'id': 298,
        'commodityCode': 'CSV5C',
        'name': '补充包 黑晶炽诚',
        'salesDate': '2025-09-12',
        'cards': <Map<String, dynamic>>[
          _card(
            id: 14709,
            code: 'CSV5C',
            name: '椰蛋树',
            number: '052/129',
            attribute: '5',
            image: 'img/298/1.png',
          ),
        ],
      },
      <String, dynamic>{
        'id': 100,
        'commodityCode': 'SV8C',
        'name': 'Other Set',
        'salesDate': '2025-01-01',
        'cards': <Map<String, dynamic>>[
          _card(
            id: 1,
            code: 'SV8C',
            name: '皮卡丘',
            number: '052/129',
            image: 'img/100/1.png',
          ),
        ],
      },
    ],
  });
}

void main() {
  final records = parseChineseDataset(_datasetJson());

  test('parses compact records from the Chinese dataset format', () {
    expect(records.length, 5);
    expect(records.first[1], 'CSV8C');
    expect(records.first[3], '公民馆');
    expect(records.first[4], '202/207');
    expect(records.first[2], '补充包 璀璨诡幻');
  });

  test('finds a Chinese card by Simplified Chinese name and number', () {
    final hits = searchChineseRecords(records, '公民馆 202/207');
    expect(hits, isNotEmpty);
    expect(hits.first[3], '公民馆');
    expect(hits.first[1], 'CSV8C');
  });

  test('matches name even when OCR inserts spaces around ex', () {
    final hits = searchChineseRecords(records, '厄诡椪 础石面具 ex 121/207');
    expect(hits, isNotEmpty);
    expect(hits.first[3], '厄诡椪 础石面具ex');
    expect(hits.first[5], 'RR'); // base rarity preferred over RR★
  });

  test('resolves a set code with the leading C dropped by OCR', () {
    final hits = searchChineseRecords(
      records,
      '椰蛋树 052/129',
      setCode: 'SV5C',
    );
    expect(hits, isNotEmpty);
    expect(hits.first[1], 'CSV5C');
    expect(hits.first[3], '椰蛋树');
  });

  test('set + collector number still finds the card when OCR name is noisy', () {
    final hits = searchChineseRecords(
      records,
      '公民官 202/207',
      setCode: 'CSV8C',
    );
    expect(hits, isNotEmpty);
    expect(hits.first[3], '公民馆');
  });

  test('prefers the printed set code over another set with same number', () {
    final hits = searchChineseRecords(
      records,
      '皮卡丘 052/129',
      setCode: 'CSV5C',
    );
    expect(hits, isNotEmpty);
    expect(hits.first[3], '椰蛋树');
    expect(hits.first[1], 'CSV5C');
  });

  test('converts a record to the WebView card map with rules', () {
    final hits = searchChineseRecords(records, '厄诡椪 础石面具 ex 121/207');
    final card = chineseRecordToCard(hits.first);
    expect(card['name'], '厄诡椪 础石面具ex');
    expect(card['game'], 'pokemon');
    expect(card['language'], 'zh-cn');
    expect(card['set'], '补充包 璀璨诡幻');
    expect(card['setId'], 'CSV8C');
    expect(card['number'], '121/207');
    expect(card['detailsLoaded'], isTrue);
    expect(card['source'], 'ptcg-chs');
    expect(
      card['imageUri'],
      'https://cdn.jsdelivr.net/gh/duanxr/PTCG-CHS-Datasets@main/img/458/336.png',
    );
    final rules = card['pokemonRules'] as Map<String, dynamic>;
    expect(rules['rulesLoaded'], isTrue);
    expect(rules['category'], 'pokemon');
    expect((rules['attacks'] as List).length, 1);
    expect((rules['attacks'] as List).first['name'], '打爆');
    expect((rules['abilities'] as List).first['name'], '础石之姿');
  });

  test('trainer card maps rules and trainer type', () {
    final hits = searchChineseRecords(records, '公民馆 202/207');
    final card = chineseRecordToCard(hits.first);
    final rules = card['pokemonRules'] as Map<String, dynamic>;
    expect(rules['category'], 'trainer');
    expect(rules['trainerType'], '竞技场');
    expect(rules['rules'], ['规则一', '规则二']);
  });

  test('empty or unrelated query returns nothing', () {
    expect(searchChineseRecords(records, ''), isEmpty);
    expect(searchChineseRecords(records, '不存在的卡 999/999'), isEmpty);
  });
}
