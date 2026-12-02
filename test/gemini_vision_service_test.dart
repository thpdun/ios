import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:snaplingua/app/data/services/gemini_vision_service.dart';

void main() {
  group('GeminiVisionService.parseInteractionResponse', () {
    final service = GeminiVisionService.instance;

    test('parses Interactions API v1 steps -> model_output JSON payload', () {
      final payloadJson = jsonEncode({
        'items': [
          {
            'word': 'Coffee Mug',
            'phonetic': '/ˈkɒf.i mʌɡ/',
            'meaning_vi': 'cốc cà phê',
            'definition_en': 'A large cup used for hot drinks like coffee.',
            'example': 'There is a white coffee mug on the desk.',
            'topic': 'Thực phẩm',
            'box_2d': [120, 200, 640, 520],
          },
          {
            'word': 'coffee mug', // duplicate should be skipped
            'phonetic': '/ˈkɒf.i mʌɡ/',
            'meaning_vi': 'cốc cà phê',
            'definition_en': 'Duplicate.',
            'example': 'Duplicate.',
            'topic': 'Đồ vật',
            'box_2d': [100, 100, 200, 200],
          },
          {
            'word': 'mechanical keyboard',
            'phonetic': '/məˈkæn.ɪ.kəl ˈkiː.bɔːrd/',
            'meaning_vi': 'bàn phím cơ',
            'definition_en': 'A keyboard with physical switches under each key.',
            'example': 'She types quickly on her mechanical keyboard.',
            'topic': 'UnknownTopic', // invalid topic falls back to Đồ vật
            'box_2d': [500, 100, 900, 950],
          },
        ],
      });

      final interactionResponse = <String, dynamic>{
        'id': 'v1_test_123',
        'status': 'completed',
        'model': 'gemini-4-hydrogen',
        'steps': [
          {
            'type': 'thought',
            'summary': 'Analyzing objects...',
          },
          {
            'type': 'model_output',
            'content': [
              {
                'type': 'text',
                'text': payloadJson,
              },
            ],
          },
        ],
      };

      final items = service.parseInteractionResponse(interactionResponse);

      expect(items.length, 2);
      expect(items[0].word, 'coffee mug');
      expect(items[0].phonetic, '/ˈkɒf.i mʌɡ/');
      expect(items[0].meaningVi, 'cốc cà phê');
      expect(items[0].topic, 'Thực phẩm');
      expect(items[0].box2d, [120, 200, 640, 520]);

      expect(items[1].word, 'mechanical keyboard');
      expect(items[1].topic, 'Đồ vật');
      expect(items[1].box2d, [500, 100, 900, 950]);
    });

    test('handles markdown code fences around JSON output', () {
      final response = <String, dynamic>{
        'steps': [
          {
            'type': 'model_output',
            'content': [
              {
                'type': 'text',
                'text': '```json\n{"items":[{"word":"headphones","phonetic":"/ˈhed.foʊnz/","meaning_vi":"tai nghe","definition_en":"Audio device worn over ears.","example":"He wears headphones to study.","topic":"Công nghệ","box_2d":[50,60,400,450]}]}\n```',
              },
            ],
          },
        ],
      };

      final items = service.parseInteractionResponse(response);
      expect(items.length, 1);
      expect(items.first.word, 'headphones');
      expect(items.first.topic, 'Công nghệ');
    });

    test('ignores invalid box_2d without failing word extraction', () {
      final response = <String, dynamic>{
        'steps': [
          {
            'type': 'model_output',
            'content': [
              {
                'type': 'text',
                'text': jsonEncode({
                  'items': [
                    {
                      'word': 'notebook',
                      'phonetic': '/ˈnoʊt.bʊk/',
                      'meaning_vi': 'quyển sổ tay',
                      'definition_en': 'A book of blank pages.',
                      'example': 'I write vocabulary in my notebook.',
                      'topic': 'Giáo dục',
                      'box_2d': [500, 500, 200, 200], // inverted box -> null
                    },
                  ],
                }),
              },
            ],
          },
        ],
      };

      final items = service.parseInteractionResponse(response);
      expect(items.length, 1);
      expect(items.first.word, 'notebook');
      expect(items.first.box2d, isNull);
    });
  });
}
