import 'package:flutter_test/flutter_test.dart';
import 'package:snaplingua/app/data/services/learning_analytics_service.dart';

void main() {
  group('AdaptiveSrsEngine', () {
    test('boosts quality for fast fluent recall (<= 3000ms)', () {
      final res = AdaptiveSrsEngine.calculateNext(
        easeFactor: 2.5,
        repetitions: 1,
        intervalDays: 1,
        confidenceLevel: 3, // Good
        reactionTimeMs: 1800, // Fast
      );

      expect(res.isCorrect, isTrue);
      expect(res.qualityScore, 5);
      expect(res.newRepetitions, 2);
      expect(res.newIntervalDays, 6);
      expect(res.newEaseFactor, greaterThanOrEqualTo(2.5));
    });

    test('dampens quality for slow hesitant recall (> 7000ms)', () {
      final res = AdaptiveSrsEngine.calculateNext(
        easeFactor: 2.5,
        repetitions: 1,
        intervalDays: 1,
        confidenceLevel: 3, // Good
        reactionTimeMs: 9500, // Hesitant
      );

      expect(res.isCorrect, isTrue);
      expect(res.qualityScore, 3);
      expect(res.newIntervalDays, 4);
      expect(res.newEaseFactor, lessThan(2.5));
    });

    test('resets interval and repetitions when learner forgets', () {
      final res = AdaptiveSrsEngine.calculateNext(
        easeFactor: 2.5,
        repetitions: 4,
        intervalDays: 21,
        confidenceLevel: 1, // Forgot
        reactionTimeMs: 4200,
      );

      expect(res.isCorrect, isFalse);
      expect(res.newRepetitions, 0);
      expect(res.newIntervalDays, 1);
      expect(res.newEaseFactor, lessThan(2.5));
    });

    test('ranks high-error slow words higher on Personal Difficulty Score', () {
      final hardWord = AdaptiveSrsEngine.computePersonalDifficultyScore(
        correctCount: 1,
        incorrectCount: 4,
        avgReactionMs: 8500,
        easeFactor: 1.5,
      );
      final easyWord = AdaptiveSrsEngine.computePersonalDifficultyScore(
        correctCount: 8,
        incorrectCount: 0,
        avgReactionMs: 1500,
        easeFactor: 2.6,
      );

      expect(hardWord, greaterThan(70));
      expect(easyWord, lessThan(10));
    });

    test('classifies 4 study time slots accurately', () {
      expect(AdaptiveSrsEngine.classifyTimeSlot(DateTime(2026, 12, 2, 8)), 'morning');
      expect(AdaptiveSrsEngine.classifyTimeSlot(DateTime(2026, 12, 2, 13)), 'noon');
      expect(AdaptiveSrsEngine.classifyTimeSlot(DateTime(2026, 12, 2, 16)), 'afternoon');
      expect(AdaptiveSrsEngine.classifyTimeSlot(DateTime(2026, 12, 2, 21)), 'evening');
      expect(AdaptiveSrsEngine.classifyTimeSlot(DateTime(2026, 12, 2, 1)), 'evening');
    });
  });

  group('CSV Export', () {
    test('escapes commas and quotes cleanly for Excel/SPSS', () {
      final csv = LearningAnalyticsService.buildCsvString([
        {
          'word': 'coffee mug',
          'meaning_vi': 'cốc, ly cà phê',
          'note': 'called "mug"',
          'synced': 1,
        },
      ]);

      expect(csv, contains('word,meaning_vi,note'));
      expect(csv, isNot(contains('synced')));
      expect(csv, contains('"cốc, ly cà phê"'));
      expect(csv, contains('"called ""mug"""'));
    });
  });

  group('Supabase PostgREST Headers', () {
    test('omits Authorization Bearer for modern sb_publishable_ keys', () {
      final read = LearningAnalyticsService.buildSupabaseHeaders(
        'sb_publishable_testKey_123',
      );
      expect(read['apikey'], 'sb_publishable_testKey_123');
      expect(read.containsKey('Authorization'), isFalse);

      final write = LearningAnalyticsService.buildSupabaseHeaders(
        'sb_publishable_testKey_123',
        isWrite: true,
      );
      expect(write['apikey'], 'sb_publishable_testKey_123');
      expect(write.containsKey('Authorization'), isFalse);
      expect(write['Prefer'], 'resolution=merge-duplicates,return=minimal');
    });

    test('includes Authorization Bearer for legacy JWT anon keys', () {
      final headers = LearningAnalyticsService.buildSupabaseHeaders(
        'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig123',
      );
      expect(
        headers['apikey'],
        'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig123',
      );
      expect(
        headers['Authorization'],
        'Bearer eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig123',
      );
    });
  });
}
