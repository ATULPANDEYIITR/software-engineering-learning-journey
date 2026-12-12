-- ============================================================
-- CAPACITY PLANNING CALCULATOR
-- PostgreSQL compatible
-- Calculates traffic, bandwidth, and storage requirements.
-- ============================================================

CREATE OR REPLACE FUNCTION calculate_capacity(
    p_daily_requests BIGINT,
    p_peak_multiplier NUMERIC,
    p_request_kb NUMERIC,
    p_response_kb NUMERIC,
    p_storage_kb NUMERIC,
    p_retention_days NUMERIC,
    p_replication_factor INTEGER,
    p_utilization_percent NUMERIC
)
RETURNS TABLE (
    metric TEXT,
    calculated_value NUMERIC,
    unit TEXT
)
LANGUAGE plpgsql
IMMUTABLE
STRICT
AS $$
DECLARE
    v_average_rps NUMERIC;
    v_peak_rps NUMERIC;
    v_ingress_mbps NUMERIC;
    v_egress_mbps NUMERIC;
    v_total_bandwidth_mbps NUMERIC;
    v_daily_storage_gb NUMERIC;
    v_retained_storage_gb NUMERIC;
    v_replicated_storage_gb NUMERIC;
    v_provisioned_storage_gb NUMERIC;

    v_seconds_per_day CONSTANT NUMERIC := 86400;
    v_bytes_per_kb CONSTANT NUMERIC := 1024;
    v_bytes_per_gb CONSTANT NUMERIC := 1000000000;
    v_bits_per_mbps CONSTANT NUMERIC := 1000000;
BEGIN

    -- Validate traffic volume.
    IF p_daily_requests <= 0 THEN
        RAISE EXCEPTION 'Daily requests must be positive.';
    END IF;

    -- Validate peak traffic assumptions.
    IF p_peak_multiplier < 1 THEN
        RAISE EXCEPTION 'Peak multiplier must be at least 1.';
    END IF;

    -- Validate data sizes.
    IF p_request_kb <= 0
       OR p_response_kb <= 0
       OR p_storage_kb <= 0 THEN
        RAISE EXCEPTION 'All data sizes must be positive.';
    END IF;

    -- Validate retention.
    IF p_retention_days <= 0 THEN
        RAISE EXCEPTION 'Retention days must be positive.';
    END IF;

    -- Validate replication.
    IF p_replication_factor < 1 THEN
        RAISE EXCEPTION 'Replication factor must be at least 1.';
    END IF;

    -- Validate storage utilization.
    IF p_utilization_percent <= 0
       OR p_utilization_percent > 100 THEN
        RAISE EXCEPTION
            'Utilization must be between 0 and 100.';
    END IF;

    -- Calculate average and peak traffic.
    v_average_rps :=
        p_daily_requests / v_seconds_per_day;

    v_peak_rps :=
        v_average_rps * p_peak_multiplier;

    -- Calculate peak network bandwidth.
    v_ingress_mbps :=
        v_peak_rps * p_request_kb *
        v_bytes_per_kb * 8 / v_bits_per_mbps;

    v_egress_mbps :=
        v_peak_rps * p_response_kb *
        v_bytes_per_kb * 8 / v_bits_per_mbps;

    v_total_bandwidth_mbps :=
        v_ingress_mbps + v_egress_mbps;

    -- Calculate storage consumption.
    v_daily_storage_gb :=
        p_daily_requests * p_storage_kb *
        v_bytes_per_kb / v_bytes_per_gb;

    v_retained_storage_gb :=
        v_daily_storage_gb * p_retention_days;

    -- Include replication overhead.
    v_replicated_storage_gb :=
        v_retained_storage_gb * p_replication_factor;

    -- Account for the target utilization percentage.
    v_provisioned_storage_gb :=
        v_replicated_storage_gb /
        (p_utilization_percent / 100);

    -- Return all capacity metrics.
    RETURN QUERY
    SELECT 'Average requests/second',
           v_average_rps, 'requests/second'
    UNION ALL
    SELECT 'Peak requests/second',
           v_peak_rps, 'requests/second'
    UNION ALL
    SELECT 'Peak ingress bandwidth',
           v_ingress_mbps, 'Mbps'
    UNION ALL
    SELECT 'Peak egress bandwidth',
           v_egress_mbps, 'Mbps'
    UNION ALL
    SELECT 'Total peak bandwidth',
           v_total_bandwidth_mbps, 'Mbps'
    UNION ALL
    SELECT 'Daily storage',
           v_daily_storage_gb, 'GB'
    UNION ALL
    SELECT 'Logical retained storage',
           v_retained_storage_gb, 'GB'
    UNION ALL
    SELECT 'Storage after replication',
           v_replicated_storage_gb, 'GB'
    UNION ALL
    SELECT 'Required provisioned storage',
           v_provisioned_storage_gb, 'GB';

END;
$$;


-- ============================================================
-- EXAMPLE EXECUTION
-- ============================================================
-- Input:
-- Daily requests:             1000000
-- Peak multiplier:            3
-- Request size:               20 KB
-- Response size:              100 KB
-- Storage per request:        5 KB
-- Retention:                  30 days
-- Replication factor:         3
-- Target utilization:         70 percent
-- ============================================================

SELECT
    metric,
    ROUND(calculated_value, 4) AS calculated_value,
    unit
FROM calculate_capacity(
    1000000,
    3,
    20,
    100,
    5,
    30,
    3,
    70
);

-- ============================================================
-- EXAMPLE INPUT VALIDATION TESTS
-- ============================================================

DO $$
BEGIN
    -- Invalid daily request count.
    BEGIN
        PERFORM calculate_capacity(
            0, 3, 20, 100, 5, 30, 3, 70
        );
        RAISE EXCEPTION 'Validation test failed.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM = 'Validation test failed.' THEN
                RAISE;
            END IF;
    END;

    -- Invalid utilization.
    BEGIN
        PERFORM calculate_capacity(
            1000000, 3, 20, 100, 5, 30, 3, 0
        );
        RAISE EXCEPTION 'Validation test failed.';
    EXCEPTION
        WHEN raise_exception THEN
            IF SQLERRM = 'Validation test failed.' THEN
                RAISE;
            END IF;
    END;

    RAISE NOTICE 'Capacity validation tests completed.';
END;
$$;

-- To remove the calculator:
-- DROP FUNCTION calculate_capacity(
--     BIGINT, NUMERIC, NUMERIC, NUMERIC,
--     NUMERIC, NUMERIC, INTEGER, NUMERIC
-- );
