import 'dart:io';
import 'package:get/get.dart';
import 'package:realm/realm.dart' as realm_db;
import 'package:snaplingua/app/data/models/realm/admin_model.dart';
import 'package:snaplingua/app/data/models/realm/auth_model.dart';
import 'package:snaplingua/app/data/models/realm/camera_model.dart';
import 'package:snaplingua/app/data/models/realm/community_model.dart';
import 'package:snaplingua/app/data/models/realm/database_schema.dart';
import 'package:snaplingua/app/data/models/realm/gamification_model.dart';
import 'package:snaplingua/app/data/models/realm/lesson_model.dart';
import 'package:snaplingua/app/data/models/realm/notification_model.dart';
import 'package:snaplingua/app/data/models/realm/survey_model.dart';
import 'package:snaplingua/app/data/models/realm/user_model.dart';
import 'package:snaplingua/app/data/models/realm/vocabulary_model.dart';

class RealmService extends GetxService {
  static RealmService get to => Get.find();

  // Increment when you change Realm models and need a migration.
  static const int _schemaVersion = 2;

  realm_db.Realm? _realm;
  // realm_db.App? _app; // TODO: Uncomment when Atlas is configured
  // realm_db.User? _currentUser; // TODO: Uncomment when Atlas is configured

  // MongoDB Atlas App configuration
  static const String appId = 'your-mongodb-atlas-app-id'; // Replace with your Atlas App ID

  // Schema configuration
  late realm_db.Configuration _config;

  // Getter for realm instance
  realm_db.Realm? get realm => (_realm != null && !_realm!.isClosed) ? _realm : null;

  /// Static factory method for initialization
  static Future<RealmService> init() async {
    final service = RealmService();
    await service._initializeRealm();
    return service;
  }

  @override
  Future<void> onInit() async {
    super.onInit();
    await _initializeRealm();
  }

  Future<void> _initializeRealm() async {
    if (_realm != null && !_realm!.isClosed) {
      return;
    }
    try {
      print('Starting Realm initialization with schema version $_schemaVersion');

      // TODO: Initialize the Realm App when Atlas App ID is configured
      // _app = realm_db.App(realm_db.AppConfiguration(appId));

      // Define schema
      _config = realm_db.Configuration.local([
        User.schema,
        SurveyResponse.schema,
        AuthSession.schema,
        PasswordReset.schema,
        // Vocabulary models
        Vocabulary.schema,
        UserVocabulary.schema,
        VocabularyReview.schema,
        Category.schema,
        UserProgress.schema,
        // Lesson models
        Lesson.schema,
        LessonContent.schema,
        UserLesson.schema,
        Exercise.schema,
        UserExercise.schema,
        // Gamification models
        Achievement.schema,
        UserAchievement.schema,
        Badge.schema,
        UserBadge.schema,
        Leaderboard.schema,
        UserStreak.schema,
        DailyChallenge.schema,
        UserDailyChallenge.schema,
        // Community models
        StudyGroup.schema,
        StudyGroupMember.schema,
        StudyGroupMessage.schema,
        Friend.schema,
        UserSession.schema,
        Competition.schema,
        CompetitionParticipant.schema,
        // Camera models
        CameraSession.schema,
        DetectedObject.schema,
        CameraHistory.schema,
        // Notification models
        Notification.schema,
        NotificationPreference.schema,
        PushToken.schema,
        // Admin models
        AdminUser.schema,
        SystemConfig.schema,
        UserReport.schema,
        ContentModerationLog.schema,
        SystemLog.schema,
        AppVersion.schema,
        // Database schema derived from PDF specification
        DbUser.schema,
        AuthProviderEntity.schema,
        UserSecurityEntity.schema,
        DeviceTokenEntity.schema,
        BadgeEntity.schema,
        UserBadgeEntity.schema,
        PhotoEntity.schema,
        DetectionEntity.schema,
        DetectionWordEntity.schema,
        DictionaryWordEntity.schema,
        PersonalWordEntity.schema,
        TopicEntity.schema,
        PersonalWordTopicEntity.schema,
        WordMergeEntity.schema,
        StudySessionEntity.schema,
        SessionItemEntity.schema,
        DailyProgressEntity.schema,
        UserGoalEntity.schema,
        PostEntity.schema,
        PostWordEntity.schema,
        PostLikeEntity.schema,
        PostCommentEntity.schema,
        PostReportEntity.schema,
        GroupEntity.schema,
        GroupMemberEntity.schema,
        GroupMessageEntity.schema,
        LeagueTierEntity.schema,
        LeagueCycleEntity.schema,
        LeagueMemberEntity.schema,
        XpTransactionEntity.schema,
        ItemEntity.schema,
        UserInventoryEntity.schema,
        NotificationSettingEntity.schema,
        NotificationEntity.schema,
        AdminActionEntity.schema,
      ], schemaVersion: _schemaVersion, migrationCallback: (migration, oldSchemaVersion) {
        print('Migrating Realm from version $oldSchemaVersion to $_schemaVersion');
        // Handle schema changes between versions.
        if (oldSchemaVersion < 2) {
          print('Migrating from version $oldSchemaVersion to version 2');
          // Properties were removed from UserVocabulary; no manual changes needed.
          // Realm will drop the fields when re-creating the objects.
        }
      });

      try {
        // Open the local Realm
        _realm = realm_db.Realm(_config);
        print('Realm initialized successfully with version $_schemaVersion');
      } catch (e) {
        if (e.toString().contains('schema version') || e.toString().contains('RLM_ERR_INVALID_SCHEMA_VERSION')) {
          print('Schema version error detected. Attempting to delete and recreate Realm file...');
          // Delete the existing realm file to resolve version conflicts
          await _deleteRealmFile();
          // Try again with fresh database
          _realm = realm_db.Realm(_config);
          print('Realm recreated successfully with version $_schemaVersion');
        } else {
          rethrow;
        }
      }
    } catch (e) {
      print('Error initializing Realm: $e');
      rethrow;
    }
  }

  Future<void> _deleteRealmFile() async {
    try {
      // Get the default realm file path and delete it
      final defaultConfig = realm_db.Configuration.local([]);
      final path = defaultConfig.path;
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        print('Deleted existing Realm file at: $path');
      }

      // Also delete associated files
      final lockFile = File('$path.lock');
      if (await lockFile.exists()) {
        await lockFile.delete();
        print('Deleted Realm lock file');
      }

      final managementFile = File('$path.management');
      if (await managementFile.exists()) {
        await managementFile.delete();
        print('Deleted Realm management file');
      }
    } catch (e) {
      print('Error deleting Realm files: $e');
    }
  }

  // Authentication methods (simplified for local development)
  Future<bool> loginWithEmailPassword({
    required String email,
    required String password,
  }) async {
    try {
      // TODO: Implement actual Atlas authentication when App ID is configured
      // For now, simulate successful login for local development
      print('Login simulation for: $email');
      return true;
    } catch (e) {
      print('Login error: $e');
      return false;
    }
  }

  Future<bool> registerWithEmailPassword({
    required String email,
    required String password,
  }) async {
    try {
      // TODO: Implement actual Atlas registration when App ID is configured
      // For now, simulate successful registration for local development
      print('Registration simulation for: $email');
      return true;
    } catch (e) {
      print('Registration error: $e');
      return false;
    }
  }

  Future<void> logout() async {
    try {
      // TODO: Implement actual logout when Atlas is configured
      print('Logout simulation');
    } catch (e) {
      print('Logout error: $e');
      rethrow;
    }
  }

  // TODO: Uncomment when implementing Atlas sync
  // Future<void> _configureSyncedRealm() async {
  //   try {
  //     // Configure sync when Atlas App is properly set up
  //     print('Sync configuration skipped - using local realm');
  //   } catch (e) {
  //     print('Sync configuration error: $e');
  //     rethrow;
  //   }
  // }

  // User data methods
  Future<User> createUser({
    required String email,
    String? displayName,
    String? avatarUrl,
    String role = 'user',
    String status = 'active',
  }) async {
    try {
      final userId = realm_db.Uuid.v4().toString();

      final user = User(
        userId,
        role,
        status,
        DateTime.now(),
        email: email,
        displayName: displayName,
        avatarUrl: avatarUrl,
        updatedAt: DateTime.now(),
      );

      final r = _realm;
      if (r == null) throw Exception('Realm not initialized');

      r.write(() {
        r.add(user);
      });

      return user;
    } catch (e) {
      print('Create user error: $e');
      rethrow;
    }
  }

  Future<void> updateUser(String userId, Map<String, dynamic> updates) async {
    try {
      final r = _realm;
      if (r == null) throw Exception('Realm not initialized');
      final user = r.find<User>(userId);
      if (user == null) throw Exception('User not found');

      r.write(() {
        if (updates.containsKey('email')) {
          user.email = updates['email'] as String?;
        }
        if (updates.containsKey('displayName')) {
          user.displayName = updates['displayName'] as String?;
        }
        if (updates.containsKey('avatarUrl')) {
          user.avatarUrl = updates['avatarUrl'] as String?;
        }
        if (updates.containsKey('role')) {
          user.role = updates['role'] as String;
        }
        if (updates.containsKey('status')) {
          user.status = updates['status'] as String;
        }
        if (updates.containsKey('updatedAt')) {
          user.updatedAt = updates['updatedAt'] as DateTime?;
        } else {
          user.updatedAt = DateTime.now();
        }
      });
    } catch (e) {
      print('Update user error: $e');
      rethrow;
    }
  }

  User? getUserById(String userId) {
    try {
      return _realm?.find<User>(userId);
    } catch (e) {
      print('Get user by id error: $e');
      return null;
    }
  }

  User? getUserByEmail({required String email}) {
    try {
      final r = _realm;
      if (r == null) return null;
      final results = r.query<User>('email == \$0', [email]);
      return results.isNotEmpty ? results.first : null;
    } catch (e) {
      print('Get user by email error: $e');
      return null;
    }
  }

  // Survey methods
  Future<void> saveSurveyResponse({
    required String userId,
    required String name,
    required String gender,
    required String birthDay,
    required String birthMonth,
    required String birthYear,
    required String purpose,
    required String studyTime,
  }) async {
    try {
      final r = _realm;
      if (r == null) throw Exception('Realm not initialized');
      final surveyId = DateTime.now().millisecondsSinceEpoch.toString();

      final survey = SurveyResponse(
        surveyId,
        userId,
        DateTime.now(),
        DateTime.now(),
        name: name,
        gender: gender,
        birthDay: birthDay,
        birthMonth: birthMonth,
        birthYear: birthYear,
        purpose: purpose,
        studyTime: studyTime,
      );

      r.write(() {
        r.add(survey);
      });

    } catch (e) {
      print('Save survey error: $e');
      rethrow;
    }
  }

  // Password reset methods
  Future<void> createPasswordReset({
    required String email,
    required String resetCode,
  }) async {
    try {
      final r = _realm;
      if (r == null) throw Exception('Realm not initialized');
      final resetId = DateTime.now().millisecondsSinceEpoch.toString();

      final passwordReset = PasswordReset(
        resetId,
        email,
        resetCode,
        DateTime.now().add(const Duration(hours: 1)), // Expires in 1 hour
        DateTime.now(),
        false,
      );

      r.write(() {
        r.add(passwordReset);
      });
    } catch (e) {
      print('Create password reset error: $e');
      rethrow;
    }
  }

  PasswordReset? getValidPasswordReset({
    required String email,
    required String resetCode,
  }) {
    final r = _realm;
    if (r == null) return null;
    final results = r.query<PasswordReset>(
      'email == \$0 AND resetCode == \$1 AND isUsed == false AND expiresAt > \$2',
      [email, resetCode, DateTime.now()],
    );
    return results.isNotEmpty ? results.first : null;
  }

  Future<void> markPasswordResetAsUsed({required String resetId}) async {
    try {
      final r = _realm;
      if (r == null) throw Exception('Realm not initialized');
      final reset = r.find<PasswordReset>(resetId);
      if (reset == null) throw Exception('Password reset not found');

      r.write(() {
        reset.isUsed = true;
      });
    } catch (e) {
      print('Mark password reset used error: $e');
      rethrow;
    }
  }

  @override
  void onClose() {
    _realm?.close();
    super.onClose();
  }
}
