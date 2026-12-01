import 'package:get/get.dart';
import 'package:realm/realm.dart';
import 'package:snaplingua/app/data/models/realm/vocabulary_model.dart';

import 'realm_service.dart';

class VocabularyService extends GetxService {
  static VocabularyService get to => Get.find<VocabularyService>();

  final RealmService _realmService = RealmService.to;

  // Status constants to keep status strings consistent across the app
  static const String statusNotStarted = 'not_started';
  static const String statusLearning = 'learning';
  static const String statusReviewing = 'reviewing';
  static const String statusLearned = 'learned';
  static const String statusMastered = 'mastered';
  static const String statusNew = 'new';

  // Create or update a custom vocabulary word and link it to a user
  Future<Vocabulary?> saveCustomWord({
    required String userId,
    required String word,
    required String translation,
    String? phonetic,
    String? example,
    String? audioUrl,
    String category = 'personal',
  }) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');
      final trimmedWord = word.trim();
      final trimmedTranslation = translation.trim();
      if (trimmedWord.isEmpty || trimmedTranslation.isEmpty) {
        throw Exception('Word and translation are required');
      }

      Vocabulary? vocab;
      realm.write(() {
        final matches =
            realm.query<Vocabulary>('word == \$0', [trimmedWord]);
        if (matches.isNotEmpty) {
          vocab = matches.first;
          vocab!
            ..translation = trimmedTranslation
            ..phonetic = phonetic ?? vocab!.phonetic
            ..pronunciation = phonetic ?? vocab!.pronunciation
            ..example = example ?? vocab!.example
            ..audioUrl = audioUrl ?? vocab!.audioUrl
            ..definition = vocab!.definition.isEmpty
                ? trimmedTranslation
                : vocab!.definition
            ..category = category
            ..isActive = true
            ..updatedAt = DateTime.now();
        } else {
          vocab = Vocabulary(
            DateTime.now().millisecondsSinceEpoch.toString(),
            trimmedWord,
            trimmedTranslation,
            'medium',
            category,
            1,
            true,
            DateTime.now(),
            pronunciation: phonetic,
            phonetic: phonetic,
            translation: trimmedTranslation,
            example: example,
            audioUrl: audioUrl,
            updatedAt: DateTime.now(),
          );
          realm.add(vocab!);
        }

        final userMatches = realm.query<UserVocabulary>(
          'userId == \$0 AND vocabularyId == \$1',
          [userId, vocab!.id],
        );

        if (userMatches.isEmpty) {
          final userVocab = UserVocabulary(
            DateTime.now().millisecondsSinceEpoch.toString(),
            userId,
            vocab!.id,
            0,
            0,
            2.5,
            1,
            0,
            0,
            false,
            false,
            statusNotStarted,
            DateTime.now(),
            nextReviewDate: DateTime.now().add(const Duration(days: 1)),
            lastReviewedAt: null,
            updatedAt: DateTime.now(),
          );
          realm.add(userVocab);
        }
      });

      return vocab;
    } catch (e) {
      print('Error saving custom word: $e');
      return null;
    }
  }

  // Get all vocabulary words
  Future<List<Vocabulary>> getAllVocabulary() async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      final results = realm.all<Vocabulary>().where((v) => v.isActive);
      return results.toList();
    } catch (e) {
      print('Error getting vocabulary: $e');
      return [];
    }
  }

  // Get vocabulary by category
  Future<List<Vocabulary>> getVocabularyByCategory(String category) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      final results = realm.all<Vocabulary>()
          .where((v) => v.category == category && v.isActive);
      return results.toList();
    } catch (e) {
      print('Error getting vocabulary by category: $e');
      return [];
    }
  }

  // Get user's vocabulary progress
  Future<List<UserVocabulary>> getUserVocabulary(String userId) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      final results = realm.all<UserVocabulary>()
          .where((uv) => uv.userId == userId);
      return results.toList();
    } catch (e) {
      print('Error getting user vocabulary: $e');
      return [];
    }
  }

  // Get words due for review
  Future<List<UserVocabulary>> getDueForReview(String userId) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      final now = DateTime.now();
      final results = realm.all<UserVocabulary>()
          .where((uv) => uv.userId == userId &&
                        uv.nextReviewDate != null &&
                        uv.nextReviewDate!.isBefore(now) &&
                        !uv.isMastered);
      return results.toList();
    } catch (e) {
      print('Error getting due vocabulary: $e');
      return [];
    }
  }

  // Add word to user's learning list
  Future<bool> addWordToLearning(String userId, String vocabularyId) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      // Check if already exists
      final existing = realm.all<UserVocabulary>()
          .where((uv) => uv.userId == userId && uv.vocabularyId == vocabularyId)
          .firstOrNull;

      if (existing != null) {
        print('Word already in learning list');
        return false;
      }

      final userVocab = UserVocabulary(
        DateTime.now().millisecondsSinceEpoch.toString(),
        userId,
        vocabularyId,
        0, // level
        0, // repetitions
        2.5, // easeFactor
        1, // interval
        0, // correctCount
        0, // incorrectCount
        false, // isMastered
        false, // isFavorite
        statusLearning, // status
        DateTime.now(),
        nextReviewDate: DateTime.now().add(Duration(days: 1)),
        lastReviewedAt: null,
        updatedAt: null,
      );

      realm.write(() => realm.add(userVocab));
      return true;
    } catch (e) {
      print('Error adding word to learning: $e');
      return false;
    }
  }

  // Submit vocabulary review
  Future<bool> submitReview(String userId, String vocabularyId, bool isCorrect, int responseTime, String reviewType) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      // Find user vocabulary
      final userVocab = realm.all<UserVocabulary>()
          .where((uv) => uv.userId == userId && uv.vocabularyId == vocabularyId)
          .firstOrNull;

      if (userVocab == null) {
        print('User vocabulary not found');
        return false;
      }

      // Create review record
      final review = VocabularyReview(
        DateTime.now().millisecondsSinceEpoch.toString(),
        userId,
        vocabularyId,
        userVocab.id,
        isCorrect,
        responseTime,
        reviewType,
        isCorrect ? 5 : 1,
        DateTime.now(),
        feedback: null,
      );

      // Update SRS algorithm
      realm.write(() {
        realm.add(review);
        _updateSRSProgress(userVocab, isCorrect);
      });

      return true;
    } catch (e) {
      print('Error submitting review: $e');
      return false;
    }
  }

  // Update SRS (Spaced Repetition System) progress
  void _updateSRSProgress(UserVocabulary userVocab, bool isCorrect) {
    final now = DateTime.now();

    if (isCorrect) {
      userVocab.correctCount++;
      userVocab.repetitions++;

      if (userVocab.repetitions == 1) {
        userVocab.interval = 1;
      } else if (userVocab.repetitions == 2) {
        userVocab.interval = 6;
      } else {
        userVocab.interval = (userVocab.interval * userVocab.easeFactor).round();
      }

      userVocab.easeFactor = userVocab.easeFactor + (0.1 - (5 - 4) * (0.08 + (5 - 4) * 0.02));
      if (userVocab.easeFactor < 1.3) userVocab.easeFactor = 1.3;

      // Check if mastered (level 8 in SRS)
      if (userVocab.repetitions >= 8 && userVocab.easeFactor >= 2.5) {
        userVocab.isMastered = true;
        userVocab.status = statusMastered;
      }
    } else {
      userVocab.incorrectCount++;
      userVocab.repetitions = 0;
      userVocab.interval = 1;
      userVocab.easeFactor = userVocab.easeFactor - 0.8;
      if (userVocab.easeFactor < 1.3) userVocab.easeFactor = 1.3;
    }

    userVocab.nextReviewDate = now.add(Duration(days: userVocab.interval));
    userVocab.lastReviewedAt = now;
    userVocab.updatedAt = now;
  }

  // Get user progress for a category
  Future<UserProgress?> getCategoryProgress(String userId, String categoryId) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      final progress = realm.all<UserProgress>()
          .where((p) => p.userId == userId && p.categoryId == categoryId)
          .firstOrNull;

      return progress;
    } catch (e) {
      print('Error getting category progress: $e');
      return null;
    }
  }

  // Search vocabulary
  Future<List<Vocabulary>> searchVocabulary(String query) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      final results = realm.all<Vocabulary>()
          .where((v) => v.isActive &&
                       (v.word.toLowerCase().contains(query.toLowerCase()) ||
                        (v.translation?.toLowerCase().contains(query.toLowerCase()) ?? false)));
      return results.toList();
    } catch (e) {
      print('Error searching vocabulary: $e');
      return [];
    }
  }

  // Hydrate user library (load default vocabulary for new users)
  Future<bool> hydrateUserLibrary({required String userId}) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) throw Exception('Realm not initialized');

      // Check if user already has vocabulary
      final existingCount = realm.all<UserVocabulary>()
          .where((uv) => uv.userId == userId).length;

      if (existingCount > 0) {
        print('User library already hydrated');
        return false;
      }

      // Add some default vocabulary for the user
      final defaultVocab = realm.all<Vocabulary>()
          .where((v) => v.isActive)
          .take(20); // Start with 20 basic words

      realm.write(() {
        for (final vocab in defaultVocab) {
          final userVocab = UserVocabulary(
            DateTime.now().millisecondsSinceEpoch.toString() + '_' + vocab.id,
            userId,
            vocab.id,
            0, // level
            0, // repetitions
            2.5, // easeFactor
            1, // interval
            0, // correctCount
            0, // incorrectCount
            false, // isMastered
            false, // isFavorite
            statusNotStarted, // status
            DateTime.now(),
            nextReviewDate: DateTime.now().add(Duration(days: 1)),
            lastReviewedAt: null,
            updatedAt: null,
          );
          realm.add(userVocab);
        }
      });

      print('User library hydrated with ${defaultVocab.length} words');
      return true;
    } catch (e) {
      print('Error hydrating user library: $e');
      return false;
    }
  }

  /// Tự động nạp 24 từ vựng mẫu (4 chủ đề) vào Realm local nếu kho từ đang trống
  /// để các chức năng Học từ mới, Ôn tập, Flashcard và Thư viện hoạt động ngay lập tức.
  Future<void> ensureStarterVocabulary({String? userId}) async {
    try {
      final realm = _realmService.realm;
      if (realm == null) return;

      final now = DateTime.now();

      final starterCategories = <Map<String, dynamic>>[
        {'id': 'cat_objects', 'name': 'Đồ vật', 'icon': '📦', 'order': 0},
        {'id': 'cat_tech', 'name': 'Công nghệ', 'icon': '💻', 'order': 1},
        {'id': 'cat_food', 'name': 'Thực phẩm', 'icon': '🍱', 'order': 2},
        {'id': 'cat_animals', 'name': 'Động vật', 'icon': '🐶', 'order': 3},
      ];

      final starterWords = <Map<String, String>>[
        // Đồ vật
        {'id': 'seed_book', 'word': 'book', 'ipa': '/bʊk/', 'vi': 'quyển sách', 'en': 'I read an English book every evening.', 'cat': 'Đồ vật'},
        {'id': 'seed_bottle', 'word': 'bottle', 'ipa': '/ˈbɒt.əl/', 'vi': 'chai nước', 'en': 'Please bring a water bottle to class.', 'cat': 'Đồ vật'},
        {'id': 'seed_cup', 'word': 'cup', 'ipa': '/kʌp/', 'vi': 'cái cốc / tách', 'en': 'She drinks a cup of coffee every morning.', 'cat': 'Đồ vật'},
        {'id': 'seed_chair', 'word': 'chair', 'ipa': '/tʃeər/', 'vi': 'cái ghế', 'en': 'Please take a seat on this chair.', 'cat': 'Đồ vật'},
        {'id': 'seed_backpack', 'word': 'backpack', 'ipa': '/ˈbæk.pæk/', 'vi': 'ba lô', 'en': 'My laptop is inside my backpack.', 'cat': 'Đồ vật'},
        {'id': 'seed_clock', 'word': 'clock', 'ipa': '/klɒk/', 'vi': 'đồng hồ', 'en': 'The clock on the wall shows nine o’clock.', 'cat': 'Đồ vật'},
        // Công nghệ
        {'id': 'seed_laptop', 'word': 'laptop', 'ipa': '/ˈlæp.tɒp/', 'vi': 'máy tính xách tay', 'en': 'I use my laptop to study English daily.', 'cat': 'Công nghệ'},
        {'id': 'seed_phone', 'word': 'phone', 'ipa': '/fəʊn/', 'vi': 'điện thoại', 'en': 'SnapLingua helps you learn words on your phone.', 'cat': 'Công nghệ'},
        {'id': 'seed_keyboard', 'word': 'keyboard', 'ipa': '/ˈkiː.bɔːd/', 'vi': 'bàn phím', 'en': 'This mechanical keyboard feels great to type on.', 'cat': 'Công nghệ'},
        {'id': 'seed_mouse', 'word': 'mouse', 'ipa': '/maʊs/', 'vi': 'chuột máy tính', 'en': 'Move the mouse to click the button.', 'cat': 'Công nghệ'},
        {'id': 'seed_camera', 'word': 'camera', 'ipa': '/ˈkæm.rə/', 'vi': 'máy ảnh', 'en': 'Point the camera at an object to learn its name.', 'cat': 'Công nghệ'},
        {'id': 'seed_screen', 'word': 'screen', 'ipa': '/skriːn/', 'vi': 'màn hình', 'en': 'The screen is bright and easy to read.', 'cat': 'Công nghệ'},
        // Thực phẩm
        {'id': 'seed_apple', 'word': 'apple', 'ipa': '/ˈæp.əl/', 'vi': 'quả táo', 'en': 'An apple a day keeps the doctor away.', 'cat': 'Thực phẩm'},
        {'id': 'seed_banana', 'word': 'banana', 'ipa': '/bəˈnɑː.nə/', 'vi': 'quả chuối', 'en': 'He ate a banana before going to the gym.', 'cat': 'Thực phẩm'},
        {'id': 'seed_orange', 'word': 'orange', 'ipa': '/ˈɒr.ɪndʒ/', 'vi': 'quả cam', 'en': 'Fresh orange juice is rich in vitamin C.', 'cat': 'Thực phẩm'},
        {'id': 'seed_coffee', 'word': 'coffee', 'ipa': '/ˈkɒf.i/', 'vi': 'cà phê', 'en': 'Would you like iced coffee or hot tea?', 'cat': 'Thực phẩm'},
        {'id': 'seed_bread', 'word': 'bread', 'ipa': '/bred/', 'vi': 'bánh mì', 'en': 'Vietnamese bread is famous around the world.', 'cat': 'Thực phẩm'},
        {'id': 'seed_cake', 'word': 'cake', 'ipa': '/keɪk/', 'vi': 'bánh ngọt', 'en': 'We bought a birthday cake for our friend.', 'cat': 'Thực phẩm'},
        // Động vật
        {'id': 'seed_cat', 'word': 'cat', 'ipa': '/kæt/', 'vi': 'con mèo', 'en': 'The little cat is sleeping on the sofa.', 'cat': 'Động vật'},
        {'id': 'seed_dog', 'word': 'dog', 'ipa': '/dɒɡ/', 'vi': 'con chó', 'en': 'Her dog loves running in the park.', 'cat': 'Động vật'},
        {'id': 'seed_bird', 'word': 'bird', 'ipa': '/bɜːd/', 'vi': 'con chim', 'en': 'A colorful bird is singing outside the window.', 'cat': 'Động vật'},
        {'id': 'seed_fish', 'word': 'fish', 'ipa': '/fɪʃ/', 'vi': 'con cá', 'en': 'Many bright fish swim in the clear water.', 'cat': 'Động vật'},
        {'id': 'seed_penguin', 'word': 'penguin', 'ipa': '/ˈpeŋ.ɡwɪn/', 'vi': 'chim cánh cụt', 'en': 'The penguin is the friendly mascot of SnapLingua.', 'cat': 'Động vật'},
        {'id': 'seed_rabbit', 'word': 'rabbit', 'ipa': '/ˈræb.ɪt/', 'vi': 'con thỏ', 'en': 'A white rabbit hopped across the garden.', 'cat': 'Động vật'},
      ];

      final hasVocab = realm.all<Vocabulary>().isNotEmpty;
      if (!hasVocab) {
        realm.write(() {
          for (final c in starterCategories) {
            final name = c['name'] as String;
            if (realm.query<Category>('name == \$0', [name]).isEmpty) {
              realm.add(Category(
                c['id'] as String,
                name,
                c['order'] as int,
                true,
                now,
                iconUrl: c['icon'] as String,
              ));
            }
          }

          for (final w in starterWords) {
            final id = w['id']!;
            if (realm.find<Vocabulary>(id) == null) {
              realm.add(Vocabulary(
                id,
                w['word']!,
                w['vi']!,
                'easy',
                w['cat']!,
                1,
                true,
                now,
                pronunciation: w['ipa'],
                phonetic: w['ipa'],
                translation: w['vi'],
                example: w['en'],
                updatedAt: now,
              ));
            }
          }
        });
        print('✅ Seeded ${starterWords.length} starter vocabulary words in Realm');
      }

      final uid = (userId ?? '').trim();
      if (uid.isNotEmpty) {
        final userCount = realm.query<UserVocabulary>('userId == \$0', [uid]).length;
        if (userCount == 0) {
          final allActive = realm.all<Vocabulary>().where((v) => v.isActive).toList();
          realm.write(() {
            for (var i = 0; i < allActive.length; i++) {
              final v = allActive[i];
              // Đánh dấu 8 từ đầu là statusLearning để nút "Ôn tập ngay" dùng được liền;
              // các từ còn lại là statusNotStarted cho nút "Học từ mới".
              final initialStatus = i < 8 ? statusLearning : statusNotStarted;
              realm.add(UserVocabulary(
                'uv_${uid}_${v.id}',
                uid,
                v.id,
                i < 8 ? 1 : 0,
                i < 8 ? 1 : 0,
                2.5,
                1,
                i < 8 ? 1 : 0,
                0,
                false,
                false,
                initialStatus,
                now,
                nextReviewDate: now,
                lastReviewedAt: i < 8 ? now : null,
                updatedAt: now,
              ));
            }
          });
          print('✅ Linked ${allActive.length} starter words for user $uid');
        }
      }
    } catch (e) {
      print('⚠️ ensureStarterVocabulary error: $e');
    }
  }
}
