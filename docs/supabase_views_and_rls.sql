-- =============================================================================
-- SnapLingua — 03 Analytical SQL Views & Row Level Security (RLS)
-- Đối tượng: Sinh viên Ngoại ngữ không chuyên (NNKC) ôn chuẩn đầu ra B1 (VSTEP)
--            tại Trường Đại học Kinh tế – Đại học Huế
-- =============================================================================
-- Mục đích: Chạy trực tiếp trên Supabase -> SQL Editor -> New query -> Run
--           (An toàn khi chạy lại nhiều lần / idempotent; không ảnh hưởng dữ liệu bảng).
-- Yêu cầu: 06 bảng quan hệ đã được tạo từ docs/supabase_schema.sql:
--          app_users, topics, vocab_cards, word_memory_states,
--          review_logs, ai_recognition_feedback
-- =============================================================================

-- =============================================================================
-- PHẦN 1: TẠO 03 VIEW SQL PHÂN TÍCH (WITH security_invoker = true)
-- =============================================================================
-- Ghi chú bảo mật PostgreSQL 15+ / Supabase Security Advisor:
--   `WITH (security_invoker = true)` bắt buộc View thực thi theo quyền & RLS
--   của người gọi (anon/authenticated) thay vì vượt qua RLS bằng quyền owner.

-- -----------------------------------------------------------------------------
-- View 1: v_daily_retention_curve
-- Mục đích: Vẽ Đường cong duy trì trí nhớ theo ngày (Daily Retention Curve)
--           theo múi giờ Việt Nam (Asia/Ho_Chi_Minh), phục vụ Dashboard cá nhân
--           & phân tích thực nghiệm Chương 3.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- View 2: v_peak_learning_windows
-- Mục đích: Phân tích hiệu suất học tập theo 4 khung giờ trong ngày
--           (Sáng / Trưa / Chiều / Tối) và tự động xếp hạng Khung giờ vàng
--           (slot_rank = 1) khớp công thức AdaptiveSrsEngine trong Flutter.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- View 3: v_ai_quality_by_topic
-- Mục đích: Tổng hợp chất lượng nhận diện ảnh AI (Gemini Vision vs YOLO11n)
--           theo 10 chủ đề đời sống B1: điểm chính xác, điểm ngữ cảnh, tỷ lệ lỗi,
--           tỷ lệ đánh giá tốt (>=4 sao) và số từ vựng trung bình/ảnh.
-- -----------------------------------------------------------------------------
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
-- (Bắt buộc trên dự án Supabase mới vì mặc định đã khóa quyền bảng của role anon)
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
-- PHẦN 2: BẬT PHÂN QUYỀN ROW LEVEL SECURITY (RLS) CHI TIẾT TRÊN 06 BẢNG
-- =============================================================================
-- Kiến trúc đang chạy (Chế độ 1 — Tương thích Firebase Auth + Flutter PostgREST):
--   - Ứng dụng Flutter xác thực tài khoản qua Firebase Auth (`user_id = uid`)
--     và đồng bộ dữ liệu bằng PostgREST Upsert (`Prefer: resolution=merge-duplicates`).
--   - Bật RLS toàn diện + tách quyền chi tiết theo nguyên tắc đặc quyền tối thiểu:
--       1) `topics`: Chỉ đọc (SELECT), khóa INSERT/UPDATE/DELETE từ client
--          để bảo vệ bộ 10 chủ đề chuẩn đầu ra B1.
--       2) `app_users`, `vocab_cards`, `word_memory_states`: Cho phép SELECT,
--          INSERT, UPDATE có ràng buộc dữ liệu hợp lệ; CHẶN DELETE từ client.
--       3) `review_logs`, `ai_recognition_feedback`: Cho phép SELECT, INSERT,
--          UPDATE (phục vụ idempotent sync); CHẶN DELETE tuyệt đối để bảo toàn
--          nhật ký hành vi & bộ Golden Dataset phục vụ phân tích Chương 3.

ALTER TABLE public.app_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.topics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vocab_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.word_memory_states ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.review_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_recognition_feedback ENABLE ROW LEVEL SECURITY;

-- Xóa các policy cũ (nếu từng chạy bản schema trước đó) để tránh trùng lặp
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

-- 2.1. Bảng `topics` — Chỉ đọc công khai (Read-only catalog)
DROP POLICY IF EXISTS "topics_select_public" ON public.topics;
CREATE POLICY "topics_select_public"
  ON public.topics
  FOR SELECT
  TO anon, authenticated
  USING (true);

-- 2.2. Bảng `app_users` — Đọc & đồng bộ hồ sơ sinh viên/admin (Chặn DELETE)
DROP POLICY IF EXISTS "app_users_select_app" ON public.app_users;
DROP POLICY IF EXISTS "app_users_insert_app" ON public.app_users;
DROP POLICY IF EXISTS "app_users_update_app" ON public.app_users;

CREATE POLICY "app_users_select_app"
  ON public.app_users
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "app_users_insert_app"
  ON public.app_users
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND role IN ('student', 'admin')
  );

CREATE POLICY "app_users_update_app"
  ON public.app_users
  FOR UPDATE
  TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND role IN ('student', 'admin')
  );

-- 2.3. Bảng `vocab_cards` — Đọc & đồng bộ thẻ từ vựng ngữ cảnh (Chặn DELETE)
DROP POLICY IF EXISTS "vocab_cards_select_app" ON public.vocab_cards;
DROP POLICY IF EXISTS "vocab_cards_insert_app" ON public.vocab_cards;
DROP POLICY IF EXISTS "vocab_cards_update_app" ON public.vocab_cards;

CREATE POLICY "vocab_cards_select_app"
  ON public.vocab_cards
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "vocab_cards_insert_app"
  ON public.vocab_cards
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

CREATE POLICY "vocab_cards_update_app"
  ON public.vocab_cards
  FOR UPDATE
  TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

-- 2.4. Bảng `word_memory_states` — Đọc & cập nhật lịch SM-2 thích ứng (Chặn DELETE)
DROP POLICY IF EXISTS "word_memory_states_select_app" ON public.word_memory_states;
DROP POLICY IF EXISTS "word_memory_states_insert_app" ON public.word_memory_states;
DROP POLICY IF EXISTS "word_memory_states_update_app" ON public.word_memory_states;

CREATE POLICY "word_memory_states_select_app"
  ON public.word_memory_states
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "word_memory_states_insert_app"
  ON public.word_memory_states
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

CREATE POLICY "word_memory_states_update_app"
  ON public.word_memory_states
  FOR UPDATE
  TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND length(trim(word)) > 0
  );

-- 2.5. Bảng `review_logs` — Nhật ký hành vi ôn tập (Bảo toàn, chặn DELETE)
DROP POLICY IF EXISTS "review_logs_select_app" ON public.review_logs;
DROP POLICY IF EXISTS "review_logs_insert_app" ON public.review_logs;
DROP POLICY IF EXISTS "review_logs_update_app" ON public.review_logs;

CREATE POLICY "review_logs_select_app"
  ON public.review_logs
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "review_logs_insert_app"
  ON public.review_logs
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND reaction_time_ms >= 0
    AND confidence_level BETWEEN 1 AND 4
  );

CREATE POLICY "review_logs_update_app"
  ON public.review_logs
  FOR UPDATE
  TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND reaction_time_ms >= 0
    AND confidence_level BETWEEN 1 AND 4
  );

-- 2.6. Bảng `ai_recognition_feedback` — Golden Dataset đánh giá AI (Chặn DELETE)
DROP POLICY IF EXISTS "ai_feedback_select_app" ON public.ai_recognition_feedback;
DROP POLICY IF EXISTS "ai_feedback_insert_app" ON public.ai_recognition_feedback;
DROP POLICY IF EXISTS "ai_feedback_update_app" ON public.ai_recognition_feedback;

CREATE POLICY "ai_feedback_select_app"
  ON public.ai_recognition_feedback
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "ai_feedback_insert_app"
  ON public.ai_recognition_feedback
  FOR INSERT
  TO anon, authenticated
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND accuracy_rating BETWEEN 1 AND 5
    AND context_rating BETWEEN 1 AND 5
  );

CREATE POLICY "ai_feedback_update_app"
  ON public.ai_recognition_feedback
  FOR UPDATE
  TO anon, authenticated
  USING (true)
  WITH CHECK (
    user_id IS NOT NULL
    AND length(trim(user_id)) > 0
    AND accuracy_rating BETWEEN 1 AND 5
    AND context_rating BETWEEN 1 AND 5
  );

-- =============================================================================
-- PHẦN 3 (THAM KHẢO MỞ RỘNG PRODUCTION): STRICT SUPABASE JWT MULTI-TENANT RLS
-- =============================================================================
-- Khi triển khai quy mô toàn trường và chuyển xác thực sang Supabase Auth JWT
-- (hoặc tích hợp Firebase JWT làm Third-Party Auth trên Supabase), bỏ comment
-- khối dưới đây để cô lập tuyệt đối dữ liệu từng sinh viên theo `auth.uid()`:
--   * Sinh viên (student): chỉ đọc/ghi bản ghi có `user_id = auth.uid()::text`
--   * Quản trị viên (admin): đọc được toàn bộ hệ thống & 03 View phân tích
--   * Vì 03 View ở Phần 1 dùng `WITH (security_invoker = true)`, chúng sẽ TỰ ĐỘNG
--     áp dụng chính sách cô lập dữ liệu này mà không cần sửa lại câu lệnh View!
--
-- /*
-- CREATE OR REPLACE FUNCTION public.is_admin()
-- RETURNS BOOLEAN
-- LANGUAGE sql
-- STABLE
-- SECURITY DEFINER
-- SET search_path = public
-- AS $$
--   SELECT EXISTS (
--     SELECT 1
--     FROM public.app_users
--     WHERE user_id = auth.uid()::text
--       AND role = 'admin'
--   );
-- $$;
--
-- -- Ví dụ áp dụng Strict Multi-Tenant cho review_logs (tương tự cho 4 bảng user khác):
-- DROP POLICY IF EXISTS "review_logs_select_app" ON public.review_logs;
-- DROP POLICY IF EXISTS "review_logs_insert_app" ON public.review_logs;
-- DROP POLICY IF EXISTS "review_logs_update_app" ON public.review_logs;
--
-- CREATE POLICY "review_logs_select_owner_or_admin"
--   ON public.review_logs FOR SELECT TO authenticated
--   USING (user_id = auth.uid()::text OR public.is_admin());
--
-- CREATE POLICY "review_logs_insert_owner"
--   ON public.review_logs FOR INSERT TO authenticated
--   WITH CHECK (user_id = auth.uid()::text);
--
-- CREATE POLICY "review_logs_update_owner"
--   ON public.review_logs FOR UPDATE TO authenticated
--   USING (user_id = auth.uid()::text)
--   WITH CHECK (user_id = auth.uid()::text);
-- */

-- =============================================================================
-- PHẦN 4: TRUY VẤN KIỂM CHỨNG NHANH (Hiển thị bảng tổng hợp 6 bảng RLS + 3 View)
-- =============================================================================
-- Ghi chú: Có thể chạy riêng 3 câu SELECT bên dưới để xem dữ liệu thực tế:
--   SELECT * FROM public.v_daily_retention_curve LIMIT 10;
--   SELECT * FROM public.v_peak_learning_windows LIMIT 10;
--   SELECT * FROM public.v_ai_quality_by_topic LIMIT 10;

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
