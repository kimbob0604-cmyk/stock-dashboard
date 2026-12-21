-- stock-dashboard SQLite 스키마
-- JSON 캐시 → SQLite 마이그레이션 (Tier 1)

-- 종목 마스터 (국내 + 미국 통합)
CREATE TABLE IF NOT EXISTS stocks (
    code TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    market TEXT NOT NULL DEFAULT '',
    sector TEXT,
    market_cap REAL,
    close REAL,
    change_pct REAL,
    volume_mn REAL,
    sectors_json TEXT,
    after_hours_price REAL,
    after_hours_change_pct REAL,
    after_hours_status TEXT,
    after_hours_time TEXT,
    is_etf INTEGER DEFAULT 0,
    market_cap_updated TEXT,
    updated_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_stocks_market ON stocks(market);
CREATE INDEX IF NOT EXISTS idx_stocks_sector ON stocks(sector);

-- 일봉 OHLCV 시계열
CREATE TABLE IF NOT EXISTS ohlcv (
    code TEXT NOT NULL,
    date TEXT NOT NULL,
    open REAL,
    high REAL,
    low REAL,
    close REAL,
    volume REAL,
    PRIMARY KEY (code, date)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS idx_ohlcv_date ON ohlcv(date);

-- 기술적 지표 캐시 (차트 API 전체 결과)
-- 차트 캐시는 시계열 전체(rsi[], macd[] 등)를 JSON으로 보관
CREATE TABLE IF NOT EXISTS chart_cache (
    code TEXT NOT NULL,
    days INTEGER NOT NULL DEFAULT 180,
    cache_date TEXT NOT NULL,
    name TEXT,
    dates_json TEXT,
    open_json TEXT,
    high_json TEXT,
    low_json TEXT,
    close_json TEXT,
    volume_json TEXT,
    bollinger_json TEXT,
    fibonacci_json TEXT,
    trendlines_json TEXT,
    analysis_json TEXT,
    rsi_macd_json TEXT,
    adx_json TEXT,
    updated_at TEXT DEFAULT (datetime('now')),
    PRIMARY KEY (code, days, cache_date)
) WITHOUT ROWID;

-- 재무 데이터
CREATE TABLE IF NOT EXISTS financial (
    code TEXT PRIMARY KEY,
    name TEXT,
    per REAL,
    eps REAL,
    estimate_per REAL,
    estimate_eps REAL,
    pbr REAL,
    bps REAL,
    dividend_yield REAL,
    market_cap REAL,
    market_cap_rank TEXT,
    industry_per REAL,
    shares_outstanding REAL,
    foreign_ratio REAL,
    annual_json TEXT,
    updated_at TEXT DEFAULT (datetime('now'))
);

-- 수급 데이터 (캐시 단위: 종목별 20일 블록)
CREATE TABLE IF NOT EXISTS flow_cache (
    code TEXT PRIMARY KEY,
    name TEXT,
    dates_json TEXT,
    close_json TEXT,
    foreign_shares_json TEXT,
    inst_shares_json TEXT,
    foreign_value_json TEXT,
    inst_value_json TEXT,
    foreign_sum_20 REAL,
    inst_sum_20 REAL,
    source TEXT,
    fetched_at TEXT,
    updated_at TEXT DEFAULT (datetime('now'))
);

-- yfinance 메타 (미국)
CREATE TABLE IF NOT EXISTS yinfo_cache (
    symbol TEXT PRIMARY KEY,
    info_json TEXT,
    updated_at TEXT DEFAULT (datetime('now'))
);

-- 종목 발굴 결과
CREATE TABLE IF NOT EXISTS discover_results (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    stage INTEGER NOT NULL,
    market TEXT NOT NULL,
    total_scanned INTEGER,
    kospi_count INTEGER,
    kosdaq_count INTEGER,
    items_json TEXT NOT NULL,
    updated_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_discover_market ON discover_results(market, updated_at DESC);

-- 알림 규칙
CREATE TABLE IF NOT EXISTS alert_rules (
    id TEXT PRIMARY KEY,
    code TEXT NOT NULL,
    name TEXT,
    market TEXT,
    rule_type TEXT NOT NULL,
    value REAL,
    message TEXT,
    enabled INTEGER DEFAULT 1,
    triggered_at TEXT,
    created_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_alerts_code ON alert_rules(code);
CREATE INDEX IF NOT EXISTS idx_alerts_enabled ON alert_rules(enabled) WHERE enabled = 1;

-- DART 종목코드 → corp_code 매핑
CREATE TABLE IF NOT EXISTS dart_corp_map (
    stock_code TEXT PRIMARY KEY,
    corp_code TEXT NOT NULL,
    corp_name TEXT,
    updated_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_dart_corp ON dart_corp_map(corp_code);

-- DART 공시 이력
CREATE TABLE IF NOT EXISTS disclosure_history (
    rcept_no TEXT PRIMARY KEY,
    corp_code TEXT,
    stock_code TEXT,
    corp_name TEXT,
    title TEXT,
    importance TEXT,
    keywords_json TEXT,
    rcept_dt TEXT,
    score INTEGER DEFAULT 0,
    alerted INTEGER DEFAULT 0,
    created_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_disc_stock ON disclosure_history(stock_code);
CREATE INDEX IF NOT EXISTS idx_disc_date ON disclosure_history(rcept_dt DESC);
CREATE INDEX IF NOT EXISTS idx_disc_importance ON disclosure_history(importance, rcept_dt DESC);

-- 알림 발송 이력 (쿨다운 관리)
CREATE TABLE IF NOT EXISTS alert_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL,
    alert_type TEXT NOT NULL,
    detail TEXT,
    alerted_at TEXT DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_alert_hist_code ON alert_history(code, alert_type, alerted_at DESC);

-- 범용 캐시 (기타 JSON 파일 통합)
CREATE TABLE IF NOT EXISTS misc_cache (
    cache_key TEXT PRIMARY KEY,
    data_json TEXT NOT NULL,
    updated_at TEXT DEFAULT (datetime('now'))
);

-- Step 5-1: 컨센서스 리비전 트래커 (migrations/008 과 동일 — Render 부팅 시 자동 생성)
CREATE TABLE IF NOT EXISTS consensus_snapshot (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    stock_code TEXT NOT NULL,
    period_type TEXT NOT NULL,
    period_year INTEGER NOT NULL,
    period_quarter INTEGER,
    snapshot_date TEXT NOT NULL,
    revenue_consensus REAL,
    op_income_consensus REAL,
    net_income_consensus REAL,
    eps_consensus REAL,
    analyst_count INTEGER,
    source TEXT DEFAULT 'naver',
    created_at TEXT DEFAULT CURRENT_TIMESTAMP,
    UNIQUE(stock_code, period_type, period_year, period_quarter, snapshot_date)
);
CREATE INDEX IF NOT EXISTS idx_csnap_lookup
    ON consensus_snapshot(stock_code, period_type, period_year, period_quarter, snapshot_date DESC);
CREATE INDEX IF NOT EXISTS idx_csnap_recent
    ON consensus_snapshot(snapshot_date DESC);
CREATE INDEX IF NOT EXISTS idx_csnap_stock_date
    ON consensus_snapshot(stock_code, snapshot_date DESC);

CREATE TABLE IF NOT EXISTS revision_alerts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    stock_code TEXT NOT NULL,
    period_type TEXT NOT NULL,
    period_year INTEGER NOT NULL,
    period_quarter INTEGER,
    metric TEXT NOT NULL,
    revision_pct REAL NOT NULL,
    window_days INTEGER NOT NULL,
    baseline_value REAL,
    current_value REAL,
    baseline_date TEXT,
    current_date TEXT,   -- ⚠️ SQLite 예약어 CURRENT_DATE 와 충돌 — 쿼리에서 "current_date" 로 인용 필수
    signal TEXT NOT NULL,
    priority INTEGER DEFAULT 3,
    alert_sent INTEGER DEFAULT 0,
    sent_at TEXT,
    created_at TEXT DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_ralert_recent
    ON revision_alerts(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ralert_stock
    ON revision_alerts(stock_code, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ralert_signal
    ON revision_alerts(signal, alert_sent, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ralert_dedupe
    ON revision_alerts(stock_code, period_type, period_year, period_quarter, metric, window_days, created_at DESC);

-- 운영 상태 (워치독 알림 중복 방지 등) — 작고 오래 남아야 하는 값만.
-- Render 무료 플랜은 디스크가 비영속이라 재시작하면 DB 가 사라진다.
-- db_backup.CORE_TABLES 에 넣어 Gist 백업/복원에 실어 보낸다.
CREATE TABLE IF NOT EXISTS ops_state (
    key        TEXT PRIMARY KEY,
    value      TEXT,
    updated_at TEXT DEFAULT CURRENT_TIMESTAMP
);

-- 신고가 '역사적=상장 이후' 의 기준값 (newhigh.py). 종목당 1행.
-- ohlcv 는 52주 + 여유만 받아 두므로 상장 이후 최고 종가는 여기 따로 둔다.
-- 그날 역사적일 수 있는 종목만 상장 이후 이력을 받아 채우고, 이후 ohlcv 새 봉으로
-- 앞으로 굴린다. db_backup.CORE_TABLES 에 넣어 재시작에도 남긴다.
CREATE TABLE IF NOT EXISTS alltime_high (
    code         TEXT PRIMARY KEY,
    max_close    REAL NOT NULL,
    max_date     TEXT,
    first_date   TEXT,
    through_date TEXT NOT NULL,
    ref_close    REAL,
    source       TEXT,
    complete     INTEGER NOT NULL DEFAULT 0,
    updated_at   TEXT
);

-- ─────────────────────────────────────────────────────────────────────────
-- Step 4-7-A 어닝 서프라이즈 표 (2026-12-21)
-- 원래 migrations/005_step4_7_earnings.py 를 손으로 돌려야만 생겼다. Render 는
-- 배포·재시작 때 디스크가 새로 깔리고 마이그레이션을 돌리지 않아, 어닝 파이프가
-- 5분마다 'no such table: earnings_actual' 로 멈춰 있었다. 같은 DDL 을 여기 두어
-- 부팅 init_db 때 항상 만들어지게 한다 (IF NOT EXISTS 라 기존 표는 그대로).
-- alert_history_v2 컬럼 추가(ALTER)는 마이그레이션에 그대로 둔다.
-- ─────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS index_universe (
    stock_code TEXT NOT NULL,
    source TEXT NOT NULL,
    rank INTEGER,
    market_cap REAL,
    added_date TEXT NOT NULL,
    removed_date TEXT,
    is_active INTEGER DEFAULT 1,
    PRIMARY KEY (stock_code, source)
);
CREATE INDEX IF NOT EXISTS idx_iu_active ON index_universe(is_active, source);

CREATE TABLE IF NOT EXISTS consensus_quarterly (
    stock_code TEXT NOT NULL,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    revenue_consensus REAL,
    revenue_high REAL,
    revenue_low REAL,
    op_consensus REAL,
    op_high REAL,
    op_low REAL,
    ni_consensus REAL,
    eps_consensus REAL,
    analyst_count INTEGER,
    source TEXT,
    collected_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (stock_code, year, quarter)
);
CREATE INDEX IF NOT EXISTS idx_cq_yq ON consensus_quarterly(year, quarter);
CREATE INDEX IF NOT EXISTS idx_cq_collected ON consensus_quarterly(collected_at DESC);

CREATE TABLE IF NOT EXISTS earnings_actual (
    stock_code TEXT NOT NULL,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    source_type TEXT NOT NULL,
    disclosure_id TEXT,
    disclosure_date TEXT,
    disclosure_title TEXT,
    revenue REAL,
    operating_profit REAL,
    net_income REAL,
    eps REAL,
    revenue_yoy_pct REAL,
    op_yoy_pct REAL,
    is_consolidated INTEGER DEFAULT 1,
    parsed_at TEXT NOT NULL,
    raw_html_path TEXT,
    PRIMARY KEY (stock_code, year, quarter, source_type)
);
CREATE INDEX IF NOT EXISTS idx_ea_yq ON earnings_actual(year, quarter);
CREATE INDEX IF NOT EXISTS idx_ea_date ON earnings_actual(disclosure_date DESC);
CREATE INDEX IF NOT EXISTS idx_ea_source ON earnings_actual(source_type, disclosure_date DESC);

CREATE TABLE IF NOT EXISTS earnings_surprise (
    stock_code TEXT NOT NULL,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    revenue_consensus REAL,
    op_consensus REAL,
    revenue_actual REAL,
    op_actual REAL,
    revenue_surprise_pct REAL,
    op_surprise_pct REAL,
    signal TEXT,
    priority INTEGER,
    alert_sent INTEGER DEFAULT 0,
    alert_sent_at TEXT,
    alert_message_preview TEXT,
    triggers TEXT,
    note TEXT,
    calculated_at TEXT NOT NULL,
    PRIMARY KEY (stock_code, year, quarter)
);
CREATE INDEX IF NOT EXISTS idx_es_signal ON earnings_surprise(signal, priority);
CREATE INDEX IF NOT EXISTS idx_es_alert ON earnings_surprise(alert_sent, alert_sent_at);
CREATE INDEX IF NOT EXISTS idx_es_calculated ON earnings_surprise(calculated_at DESC);

CREATE TABLE IF NOT EXISTS earnings_alert_queue (
    stock_code TEXT NOT NULL,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    expected_announce_date TEXT,
    confidence TEXT,
    pre_alert_d3_sent INTEGER DEFAULT 0,
    pre_alert_d3_sent_at TEXT,
    pre_alert_d1_sent INTEGER DEFAULT 0,
    pre_alert_d1_sent_at TEXT,
    actual_announce_date TEXT,
    queue_resolved INTEGER DEFAULT 0,
    resolved_at TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (stock_code, year, quarter)
);
CREATE INDEX IF NOT EXISTS idx_eaq_pending ON earnings_alert_queue(queue_resolved, expected_announce_date);
CREATE INDEX IF NOT EXISTS idx_eaq_d1 ON earnings_alert_queue(pre_alert_d1_sent, expected_announce_date)
    WHERE queue_resolved = 0;

-- Step 4 알림 이력 (migrations/004 + 005 컬럼 + 어닝 알림이 쓰는 signal/priority/
-- message_preview). 어닝 알림은 보낸 뒤 여기 한 줄을 남긴다 (2026-12-21).
CREATE TABLE IF NOT EXISTS alert_history_v2 (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    stock_code TEXT NOT NULL,
    stock_name TEXT,
    alert_type TEXT NOT NULL,
    alert_score REAL,
    theme_id TEXT,
    layer_id TEXT,
    segment_id TEXT,
    is_bottleneck INTEGER DEFAULT 0,
    payload TEXT,
    signal TEXT,
    priority INTEGER,
    message_preview TEXT,
    sent_at TEXT DEFAULT (datetime('now', 'localtime')),
    sent_status TEXT DEFAULT 'PENDING',
    telegram_message_id TEXT,
    error_message TEXT,
    price_at_alert REAL,
    performance_3d REAL,
    performance_5d REAL,
    performance_7d REAL,
    performance_30d REAL,
    tracking_completed INTEGER DEFAULT 0,
    tracked_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_alert2_stock_type ON alert_history_v2(stock_code, alert_type);
CREATE INDEX IF NOT EXISTS idx_alert2_sent ON alert_history_v2(sent_at DESC);
CREATE INDEX IF NOT EXISTS idx_alert2_dedupe ON alert_history_v2(stock_code, alert_type, sent_at DESC);
CREATE INDEX IF NOT EXISTS idx_ahv2_tracking ON alert_history_v2(tracking_completed, sent_at);
