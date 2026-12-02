-- =============================================================================
-- SnapLingua — Relational PostgreSQL Schema for Supabase
-- Đề tài: Xây dựng nền tảng học từ vựng tiếng Anh từ ngữ cảnh đời sống
--         tích hợp phân tích dữ liệu hành vi và gợi ý ôn tập thích ứng
-- Đối tượng: Sinh viên Ngoại ngữ không chuyên (NNKC) ôn chuẩn đầu ra B1 (VSTEP)
--            tại Trường Đại học Kinh tế – Đại học Huế
-- =============================================================================
-- Hướng dẫn:
--   - Chạy toàn bộ file này trong Supabase -> SQL Editor -> New query -> Run
--     để khởi tạo đầy đủ 06 bảng quan hệ + 03 View phân tích + phân quyền RLS.
--   - Nếu bạn ĐÃ tạo 06 bảng trước đó và chỉ muốn tạo/cập nhật 03 View + RLS,
--     có thể chạy file riêng: docs/supabase_views_and_rls.sql
-- =============================================================================

-- 1. Bảng người dùng (phân quyền Sinh viên / Quản trị viên)
CREATE TABLE IF NOT EXISTS public.app_users (
  user_id TEXT PRIMARY KEY,
  email TEXT,
  display_name TEXT NOT NULL DEFAULT 'Sinh viên',
  role TEXT NOT NULL DEFAULT 'student' CHECK (role IN ('student', 'admin')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Bảng chủ đề từ vựng chuẩn hóa (10 chủ đề đời sống B1 NNKC/VSTEP + Khác)
CREATE TABLE IF NOT EXISTS public.topics (
  topic_id SERIAL PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  description TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.topics (name, description) VALUES
  ('Đời sống & Nhà ở', 'Đồ dùng gia đình, phòng trọ, sinh hoạt hằng ngày (B1)'),
  ('Ẩm thực & Ăn uống', 'Món ăn, thức uống, dụng cụ bếp, quán ăn sinh viên (B1)'),
  ('Học tập & Trường học', 'Giảng đường, thư viện, sách vở, dụng cụ học tập (B1)'),
  ('Công nghệ & Thiết bị', 'Máy tính, điện thoại, thiết bị điện tử, internet (B1)'),
  ('Mua sắm & Thời trang', 'Trang phục, phụ kiện cá nhân, cửa hàng, tiêu dùng (B1)'),
  ('Giao thông & Du lịch', 'Phương tiện đi lại, hạ tầng, hành lý, địa điểm (B1)'),
  ('Sức khỏe & Thể thao', 'Dụng cụ tập luyện, chăm sóc sức khỏe, y tế cơ bản (B1)'),
  ('Thiên nhiên & Môi trường', 'Cây cối, động vật, thời tiết, không gian xanh (B1)'),
  ('Công việc & Văn phòng', 'Bàn làm việc, tài liệu, thiết bị văn phòng, nghề nghiệp (B1)'),
  ('Sở thích & Giải trí', 'Nhạc cụ, sách báo, nghệ thuật, hoạt động thư giãn (B1)'),
  ('Khác', 'Các vật thể và ngữ cảnh đời sống mở rộng khác')
ON CONFLICT (name) DO NOTHING;

-- 3. Bảng thẻ từ vựng ngữ cảnh sinh từ AI hoặc người dùng
CREATE TABLE IF NOT EXISTS public.vocab_cards (
  card_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.app_users(user_id) ON DELETE CASCADE,
  word TEXT NOT NULL,
  phonetic TEXT DEFAULT '',
  meaning_vi TEXT NOT NULL,
  definition_en TEXT DEFAULT '',
  example_en TEXT DEFAULT '',
  topic_name TEXT NOT NULL DEFAULT 'Đời sống & Nhà ở',
  cefr_level TEXT NOT NULL DEFAULT 'B1' CHECK (cefr_level IN ('A1', 'A2', 'B1', 'B2')),
  source_engine TEXT NOT NULL DEFAULT 'gemini' CHECK (source_engine IN ('gemini', 'yolo', 'manual', 'starter')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Bổ sung an toàn cột cefr_level nếu bảng vocab_cards đã tồn tại từ bản cũ
ALTER TABLE public.vocab_cards
  ADD COLUMN IF NOT EXISTS cefr_level TEXT NOT NULL DEFAULT 'B1';

CREATE INDEX IF NOT EXISTS idx_vocab_cards_user ON public.vocab_cards(user_id);
CREATE INDEX IF NOT EXISTS idx_vocab_cards_topic ON public.vocab_cards(topic_name);
CREATE INDEX IF NOT EXISTS idx_vocab_cards_cefr ON public.vocab_cards(cefr_level);

-- 4. Bảng trạng thái ghi nhớ SRS thích ứng theo từng từ & người học
CREATE TABLE IF NOT EXISTS public.word_memory_states (
  state_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.app_users(user_id) ON DELETE CASCADE,
  word TEXT NOT NULL,
  meaning_vi TEXT DEFAULT '',
  topic_name TEXT DEFAULT 'Đời sống & Nhà ở',
  ease_factor DOUBLE PRECISION NOT NULL DEFAULT 2.5,
  repetitions INTEGER NOT NULL DEFAULT 0,
  interval_days INTEGER NOT NULL DEFAULT 1,
  correct_count INTEGER NOT NULL DEFAULT 0,
  incorrect_count INTEGER NOT NULL DEFAULT 0,
  avg_reaction_ms INTEGER NOT NULL DEFAULT 0,
  difficulty_score DOUBLE PRECISION NOT NULL DEFAULT 0,
  next_review_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_reviewed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (user_id, word)
);

CREATE INDEX IF NOT EXISTS idx_memory_states_due ON public.word_memory_states(user_id, next_review_at);
CREATE INDEX IF NOT EXISTS idx_memory_states_diff ON public.word_memory_states(user_id, difficulty_score DESC);

-- 5. Bảng nhật ký hành vi ôn tập chi tiết (phục vụ Learning Analytics)
CREATE TABLE IF NOT EXISTS public.review_logs (
  log_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.app_users(user_id) ON DELETE CASCADE,
  word TEXT NOT NULL,
  topic_name TEXT DEFAULT 'Đời sống & Nhà ở',
  review_mode TEXT NOT NULL DEFAULT 'flashcard' CHECK (review_mode IN ('flashcard', 'quiz', 'srs_round2', 'srs_round3')),
  is_correct BOOLEAN NOT NULL,
  confidence_level SMALLINT NOT NULL CHECK (confidence_level BETWEEN 1 AND 4),
  reaction_time_ms INTEGER NOT NULL CHECK (reaction_time_ms >= 0),
  quality_score SMALLINT NOT NULL CHECK (quality_score BETWEEN 0 AND 5),
  ease_after DOUBLE PRECISION NOT NULL DEFAULT 2.5,
  interval_after_days INTEGER NOT NULL DEFAULT 1,
  hour_of_day SMALLINT NOT NULL CHECK (hour_of_day BETWEEN 0 AND 23),
  time_slot TEXT NOT NULL CHECK (time_slot IN ('morning', 'noon', 'afternoon', 'evening')),
  reviewed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_review_logs_user_date ON public.review_logs(user_id, reviewed_at DESC);
CREATE INDEX IF NOT EXISTS idx_review_logs_slot ON public.review_logs(time_slot);

-- 6. Bảng đánh giá chất lượng nhận diện ảnh AI (Golden Dataset & Phân tích lỗi)
CREATE TABLE IF NOT EXISTS public.ai_recognition_feedback (
  feedback_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.app_users(user_id) ON DELETE CASCADE,
  detection_engine TEXT NOT NULL CHECK (detection_engine IN ('gemini', 'yolo')),
  model_name TEXT DEFAULT '',
  detected_words_count INTEGER NOT NULL DEFAULT 0,
  detected_words_csv TEXT DEFAULT '',
  primary_topic TEXT DEFAULT 'Đời sống & Nhà ở',
  accuracy_rating SMALLINT NOT NULL CHECK (accuracy_rating BETWEEN 1 AND 5),
  context_rating SMALLINT NOT NULL CHECK (context_rating BETWEEN 1 AND 5),
  error_category TEXT NOT NULL DEFAULT 'none'
    CHECK (error_category IN ('none', 'wrong_label', 'missed_object', 'poor_lighting', 'wrong_meaning', 'other')),
  comment TEXT DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ai_feedback_topic ON public.ai_recognition_feedback(primary_topic);
CREATE INDEX IF NOT EXISTS idx_ai_feedback_engine ON public.ai_recognition_feedback(detection_engine);

-- =============================================================================
-- 03 Analytical SQL Views (WITH security_invoker = true — chuẩn Supabase PG 15+)
-- Phục vụ trực quan hóa Dashboard & Báo cáo thực nghiệm Chương 3
-- =============================================================================

-- View 1: Đường cong duy trì trí nhớ theo ngày (Daily Retention Curve — UTC+7)
DROP VIEW IF EXISTS public.v_daily_retention_curve CASCADE;

CREATE VIEW public.v_daily_retention_curve
WITH (security_invoker = true) AS
SELECT
  user_id,
  DATE(reviewed_at AT TIME ZONE 'Asia/Ho_Chi_Minh') AS review_date,
  COUNT(*) AS total_reviews,
  COUNT(*) FILTER (WHERE is_correct) AS correct_reviews,
  ROUND(100.0 * AVG(CASE WHEN is_correct THEN 1.0 ELSE 0.0 END), 2) AS retention_rate_pct,
  ROUND(AVG(reaction_time_ms))::INTEGER AS avg_reaction_ms,
  COUNT(*) FILTER (WHERE NOT is_correct) AS incorrect_reviews,
  ROUND(AVG(confidence_level)::NUMERIC, 2) AS avg_confidence,
  ROUND(AVG(quality_score)::NUMERIC, 2) AS avg_quality_score
FROM public.review_logs
GROUP BY user_id, DATE(reviewed_at AT TIME ZONE 'Asia/Ho_Chi_Minh')
ORDER BY review_date DESC;

COMMENT ON VIEW public.v_daily_retention_curve IS
  'Đường cong tỷ lệ ghi nhớ theo ngày (UTC+7), tốc độ phản hồi (ms) và mức tự tin trung bình của từng sinh viên.';

-- View 2: Hiệu suất theo 4 khung giờ học & xếp hạng Khung giờ vàng (Peak Window)
DROP VIEW IF EXISTS public.v_peak_learning_windows CASCADE;

CREATE VIEW public.v_peak_learning_windows
WITH (security_invoker = true) AS
WITH slot_agg AS (
  SELECT
    user_id,
    time_slot,
    COUNT(*) AS total_reviews,
    COUNT(*) FILTER (WHERE is_correct) AS correct_reviews,
    ROUND(100.0 * AVG(CASE WHEN is_correct THEN 1.0 ELSE 0.0 END), 2) AS retention_rate_pct,
    ROUND(AVG(reaction_time_ms))::INTEGER AS avg_reaction_ms,
    ROUND(AVG(confidence_level)::NUMERIC, 2) AS avg_confidence,
    ROUND(
      (
        100.0 * AVG(CASE WHEN is_correct THEN 1.0 ELSE 0.0 END)
        - (AVG(reaction_time_ms) / 2000.0)
      )::NUMERIC,
      2
    ) AS efficiency_score
  FROM public.review_logs
  GROUP BY user_id, time_slot
)
SELECT
  user_id,
  time_slot,
  total_reviews,
  retention_rate_pct,
  avg_reaction_ms,
  correct_reviews,
  avg_confidence,
  efficiency_score,
  CASE time_slot
    WHEN 'morning'   THEN 'Sáng (05h-11h59)'
    WHEN 'noon'      THEN 'Trưa (12h-14h59)'
    WHEN 'afternoon' THEN 'Chiều (15h-18h59)'
    ELSE                  'Tối (19h-04h59)'
  END AS time_slot_label_vi,
  RANK() OVER (
    PARTITION BY user_id
    ORDER BY efficiency_score DESC, retention_rate_pct DESC, avg_reaction_ms ASC
  ) AS slot_rank
FROM slot_agg
ORDER BY user_id, slot_rank;

COMMENT ON VIEW public.v_peak_learning_windows IS
  'Hiệu suất ghi nhớ theo 4 khung giờ học trong ngày và xếp hạng khung giờ vàng (slot_rank = 1) cho từng sinh viên.';

-- View 3: Chất lượng nhận diện AI (Gemini vs YOLO11n) theo chủ đề đời sống B1
DROP VIEW IF EXISTS public.v_ai_quality_by_topic CASCADE;

CREATE VIEW public.v_ai_quality_by_topic
WITH (security_invoker = true) AS
SELECT
  primary_topic,
  detection_engine,
  COUNT(*) AS sample_count,
  ROUND(AVG(accuracy_rating)::NUMERIC, 2) AS avg_accuracy_rating,
  ROUND(AVG(context_rating)::NUMERIC, 2) AS avg_context_rating,
  COUNT(*) FILTER (WHERE error_category <> 'none') AS error_count,
  ROUND(
    100.0 * COUNT(*) FILTER (WHERE error_category <> 'none') / NULLIF(COUNT(*), 0),
    2
  ) AS error_rate_pct,
  ROUND(
    100.0 * COUNT(*) FILTER (WHERE accuracy_rating >= 4) / NULLIF(COUNT(*), 0),
    2
  ) AS high_accuracy_pct,
  ROUND(AVG(detected_words_count)::NUMERIC, 2) AS avg_detected_words
FROM public.ai_recognition_feedback
GROUP BY primary_topic, detection_engine
ORDER BY sample_count DESC, avg_accuracy_rating DESC;

COMMENT ON VIEW public.v_ai_quality_by_topic IS
  'Đánh giá chất lượng nhận diện AI (Gemini vs YOLO11n) theo chủ đề B1 phục vụ Admin Dashboard & bảng thực nghiệm Chương 3.';

-- Cấp quyền mức Schema + Bảng + View rõ ràng cho Supabase PostgREST (Layer 1)
GRANT USAGE ON SCHEMA public TO anon, authenticated;

REVOKE ALL ON public.topics FROM anon, authenticated;
GRANT SELECT ON public.topics TO anon, authenticated;

REVOKE ALL ON
  public.app_users,
  public.vocab_cards,
  public.word_memory_states,
  public.review_logs,
  public.ai_recognition_feedback
FROM anon, authenticated;

GRANT SELECT, INSERT, UPDATE ON
  public.app_users,
  public.vocab_cards,
  public.word_memory_states,
  public.review_logs,
  public.ai_recognition_feedback
TO anon, authenticated;

GRANT SELECT ON public.v_daily_retention_curve TO anon, authenticated;
GRANT SELECT ON public.v_peak_learning_windows TO anon, authenticated;
GRANT SELECT ON public.v_ai_quality_by_topic TO anon, authenticated;

-- =============================================================================
-- Row Level Security (RLS) — Phân quyền chi tiết trên toàn bộ 06 bảng
-- =============================================================================
-- Chế độ mặc định (tương thích Firebase Auth + Flutter PostgREST sync):
--   - `topics`: chỉ đọc (SELECT) từ client để bảo vệ danh mục 10 chủ đề B1.
--   - 05 bảng dữ liệu người học: cho phép SELECT, INSERT, UPDATE có kiểm soát
--     ràng buộc dữ liệu; CHẶN DELETE từ client để bảo toàn dữ liệu thực nghiệm.
--   - Tham khảo chế độ Strict Supabase JWT Multi-Tenant (cô lập theo auth.uid()
--     & vai trò admin) trong file docs/supabase_views_and_rls.sql (Phần 3).

ALTER TABLE public.app_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.topics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vocab_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.word_memory_states ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.review_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_recognition_feedback ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'app_users',
    'topics',
    'vocab_cards',
    'word_memory_states',
    'review_logs',
    'ai_recognition_feedback'
  ]
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS "allow_app_access_%I" ON public.%I;', tbl, tbl);
  END LOOP;
END $$;

-- 1) topics: Read-only catalog
DROP POLICY IF EXISTS "topics_select_public" ON public.topics;
CREATE POLICY "topics_select_public"
  ON public.topics FOR SELECT TO anon, authenticated
  USING (true);

-- 2) app_users: SELECT / INSERT / UPDATE (Chặn DELETE)
DROP POLICY IF EXISTS "app_users_select_app" ON public.app_users;
DROP POLICY IF EXISTS "app_users_insert_app" ON public.app_users;
DROP POLICY IF EXISTS "app_users_update_app" ON public.app_users;

CREATE POLICY "app_users_select_app"
  ON public.app_users FOR SELECT TO anon, authenticated
  USING (true);

CREATE POLICY "app_users_insert_app"
  ON public.app_users FOR INSERT TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND role IN ('student', 'admin')
  );

CREATE POLICY "app_users_update_app"
  ON public.app_users FOR UPDATE TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND role IN ('student', 'admin')
  );

-- 3) vocab_cards: SELECT / INSERT / UPDATE (Chặn DELETE)
DROP POLICY IF EXISTS "vocab_cards_select_app" ON public.vocab_cards;
DROP POLICY IF EXISTS "vocab_cards_insert_app" ON public.vocab_cards;
DROP POLICY IF EXISTS "vocab_cards_update_app" ON public.vocab_cards;

CREATE POLICY "vocab_cards_select_app"
  ON public.vocab_cards FOR SELECT TO anon, authenticated
  USING (true);

CREATE POLICY "vocab_cards_insert_app"
  ON public.vocab_cards FOR INSERT TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

CREATE POLICY "vocab_cards_update_app"
  ON public.vocab_cards FOR UPDATE TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

-- 4) word_memory_states: SELECT / INSERT / UPDATE (Chặn DELETE)
DROP POLICY IF EXISTS "word_memory_states_select_app" ON public.word_memory_states;
DROP POLICY IF EXISTS "word_memory_states_insert_app" ON public.word_memory_states;
DROP POLICY IF EXISTS "word_memory_states_update_app" ON public.word_memory_states;

CREATE POLICY "word_memory_states_select_app"
  ON public.word_memory_states FOR SELECT TO anon, authenticated
  USING (true);

CREATE POLICY "word_memory_states_insert_app"
  ON public.word_memory_states FOR INSERT TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

CREATE POLICY "word_memory_states_update_app"
  ON public.word_memory_states FOR UPDATE TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

-- 5) review_logs: SELECT / INSERT / UPDATE (Chặn DELETE bảo toàn nhật ký)
DROP POLICY IF EXISTS "review_logs_select_app" ON public.review_logs;
DROP POLICY IF EXISTS "review_logs_insert_app" ON public.review_logs;
DROP POLICY IF EXISTS "review_logs_update_app" ON public.review_logs;

CREATE POLICY "review_logs_select_app"
  ON public.review_logs FOR SELECT TO anon, authenticated
  USING (true);

CREATE POLICY "review_logs_insert_app"
  ON public.review_logs FOR INSERT TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND reaction_time_ms >= 0
    AND confidence_level BETWEEN 1 AND 4
  );

CREATE POLICY "review_logs_update_app"
  ON public.review_logs FOR UPDATE TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND reaction_time_ms >= 0
    AND confidence_level BETWEEN 1 AND 4
  );

-- 6) ai_recognition_feedback: SELECT / INSERT / UPDATE (Chặn DELETE Golden Dataset)
DROP POLICY IF EXISTS "ai_feedback_select_app" ON public.ai_recognition_feedback;
DROP POLICY IF EXISTS "ai_feedback_insert_app" ON public.ai_recognition_feedback;
DROP POLICY IF EXISTS "ai_feedback_update_app" ON public.ai_recognition_feedback;

CREATE POLICY "ai_feedback_select_app"
  ON public.ai_recognition_feedback FOR SELECT TO anon, authenticated
  USING (true);

CREATE POLICY "ai_feedback_insert_app"
  ON public.ai_recognition_feedback FOR INSERT TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND accuracy_rating BETWEEN 1 AND 5
    AND context_rating BETWEEN 1 AND 5
  );

CREATE POLICY "ai_feedback_update_app"
  ON public.ai_recognition_feedback FOR UPDATE TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND accuracy_rating BETWEEN 1 AND 5
    AND context_rating BETWEEN 1 AND 5
  );

-- Kiểm chứng nhanh sau khi chạy
SELECT
  '1. TABLE (RLS)' AS object_type,
  t.tablename::TEXT AS object_name,
  CASE WHEN t.rowsecurity THEN 'RLS ENABLED' ELSE 'RLS DISABLED' END AS status,
  (
    SELECT COUNT(*)::TEXT || ' policies (' || COALESCE(STRING_AGG(p.cmd, ', ' ORDER BY p.cmd), 'none') || ')'
    FROM pg_policies p
    WHERE p.schemaname = 'public' AND p.tablename = t.tablename
  ) AS details
FROM pg_tables t
WHERE t.schemaname = 'public'
  AND t.tablename IN (
    'app_users',
    'topics',
    'vocab_cards',
    'word_memory_states',
    'review_logs',
    'ai_recognition_feedback'
  )
UNION ALL
SELECT
  '2. VIEW (ANALYTICS)' AS object_type,
  c.relname::TEXT AS object_name,
  CASE
    WHEN COALESCE(array_to_string(c.reloptions, ','), '') LIKE '%security_invoker=true%'
      THEN 'ACTIVE (security_invoker=true)'
    ELSE 'ACTIVE'
  END AS status,
  COALESCE(obj_description(c.oid, 'pg_class'), '') AS details
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind = 'v'
  AND c.relname IN (
    'v_daily_retention_curve',
    'v_peak_learning_windows',
    'v_ai_quality_by_topic'
  )
ORDER BY object_type, object_name;
