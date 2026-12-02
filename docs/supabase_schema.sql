-- =============================================================================
-- SnapLingua — Relational PostgreSQL Schema for Supabase
-- Đề tài: Xây dựng nền tảng học từ vựng tiếng Anh từ ngữ cảnh đời sống
--         tích hợp phân tích dữ liệu hành vi và gợi ý ôn tập thích ứng
-- =============================================================================
-- Hướng dẫn: Dán toàn bộ nội dung file này vào Supabase -> SQL Editor -> Run.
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

-- 2. Bảng chủ đề từ vựng chuẩn hóa
CREATE TABLE IF NOT EXISTS public.topics (
  topic_id SERIAL PRIMARY KEY,
  name TEXT NOT NULL UNIQUE,
  description TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.topics (name, description) VALUES
  ('Động vật', 'Từ vựng về động vật và sinh vật'),
  ('Thực phẩm', 'Đồ ăn, thức uống, nguyên liệu'),
  ('Đồ vật', 'Vật dụng đời sống hằng ngày'),
  ('Giao thông', 'Phương tiện và hạ tầng giao thông'),
  ('Thiên nhiên', 'Cây cối, thời tiết, cảnh quan'),
  ('Công nghệ', 'Thiết bị điện tử, máy tính, phần mềm'),
  ('Giáo dục', 'Học tập, giảng đường, tài liệu'),
  ('Y tế', 'Sức khỏe và thiết bị y tế'),
  ('Thể thao', 'Dụng cụ và hoạt động thể thao'),
  ('Du lịch', 'Địa điểm, hành lý, trải nghiệm'),
  ('Khác', 'Các chủ đề mở rộng khác')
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
  topic_name TEXT NOT NULL DEFAULT 'Đồ vật',
  source_engine TEXT NOT NULL DEFAULT 'gemini' CHECK (source_engine IN ('gemini', 'yolo', 'manual', 'starter')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_vocab_cards_user ON public.vocab_cards(user_id);
CREATE INDEX IF NOT EXISTS idx_vocab_cards_topic ON public.vocab_cards(topic_name);

-- 4. Bảng trạng thái ghi nhớ SRS thích ứng theo từng từ & người học
CREATE TABLE IF NOT EXISTS public.word_memory_states (
  state_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES public.app_users(user_id) ON DELETE CASCADE,
  word TEXT NOT NULL,
  meaning_vi TEXT DEFAULT '',
  topic_name TEXT DEFAULT 'Đồ vật',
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
  topic_name TEXT DEFAULT 'Đồ vật',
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
  primary_topic TEXT DEFAULT 'Đồ vật',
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
-- Analytical SQL Views (phục vụ trực quan hóa Dashboard & Báo cáo Chương 3)
-- =============================================================================

-- View 1: Đường cong duy trì trí nhớ theo ngày (Daily Retention Rate)
CREATE OR REPLACE VIEW public.v_daily_retention_curve AS
SELECT
  user_id,
  DATE(reviewed_at AT TIME ZONE 'Asia/Ho_Chi_Minh') AS review_date,
  COUNT(*) AS total_reviews,
  SUM(CASE WHEN is_correct THEN 1 ELSE 0 END) AS correct_reviews,
  ROUND(100.0 * AVG(CASE WHEN is_correct THEN 1.0 ELSE 0.0 END), 2) AS retention_rate_pct,
  ROUND(AVG(reaction_time_ms))::INTEGER AS avg_reaction_ms
FROM public.review_logs
GROUP BY user_id, DATE(reviewed_at AT TIME ZONE 'Asia/Ho_Chi_Minh')
ORDER BY review_date DESC;

-- View 2: Hiệu suất theo khung giờ học (Peak Learning Window)
CREATE OR REPLACE VIEW public.v_peak_learning_windows AS
SELECT
  user_id,
  time_slot,
  COUNT(*) AS total_reviews,
  ROUND(100.0 * AVG(CASE WHEN is_correct THEN 1.0 ELSE 0.0 END), 2) AS retention_rate_pct,
  ROUND(AVG(reaction_time_ms))::INTEGER AS avg_reaction_ms
FROM public.review_logs
GROUP BY user_id, time_slot;

-- View 3: Chất lượng nhận diện AI theo chủ đề & mô hình
CREATE OR REPLACE VIEW public.v_ai_quality_by_topic AS
SELECT
  primary_topic,
  detection_engine,
  COUNT(*) AS sample_count,
  ROUND(AVG(accuracy_rating)::NUMERIC, 2) AS avg_accuracy_rating,
  ROUND(AVG(context_rating)::NUMERIC, 2) AS avg_context_rating,
  SUM(CASE WHEN error_category <> 'none' THEN 1 ELSE 0 END) AS error_count
FROM public.ai_recognition_feedback
GROUP BY primary_topic, detection_engine
ORDER BY sample_count DESC;

-- =============================================================================
-- Row Level Security (RLS) — Cho phép ứng dụng mobile thử nghiệm đọc/ghi an toàn
-- Lưu ý: Với phiên bản thử nghiệm KLTN dùng Firebase Auth định danh user_id,
-- bật RLS kèm policy cho role anon/authenticated để REST API hoạt động ổn định.
-- =============================================================================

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
    EXECUTE format(
      'CREATE POLICY "allow_app_access_%I" ON public.%I FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);',
      tbl, tbl
    );
  END LOOP;
END $$;
