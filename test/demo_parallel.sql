--------------------------------------------------------------------------------
-- Демонстрация многопоточной пакетной проверки СНИЛС через DBMS_PARALLEL_EXECUTE.
-- Требуются привилегии: CREATE JOB (для DBMS_PARALLEL_EXECUTE).
-- Запуск: SET SERVEROUTPUT ON;  @test/demo_parallel.sql
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED

-- 1. Тестовая таблица с большим объёмом данных.
CREATE TABLE snils_bulk_demo (
  id       NUMBER PRIMARY KEY,
  snils    VARCHAR2(20),
  snils_ok VARCHAR2(1)
);

-- 2. Генерируем ~200 000 строк: часть валидных, часть — нет.
INSERT /*+ APPEND */ INTO snils_bulk_demo (id, snils)
SELECT lvl,
       CASE
         WHEN MOD(lvl, 3) = 0
           -- Заведомо валидный: считаем контрольное число «на лету».
           THEN base || pkg_snils.control_number(base)
         ELSE
           -- Заведомо (почти всегда) невалидный: портим контрольное число.
           base || LPAD(MOD(lvl, 100), 2, '0')
       END AS snils
  FROM (
    SELECT LEVEL AS lvl,
           LPAD(TO_CHAR(100000000 + LEVEL), 9, '0') AS base
      FROM dual
    CONNECT BY LEVEL <= 200000
  );
COMMIT;

-- 3. Запускаем многопоточную проверку (8 потоков).
DECLARE
  l_cnt   NUMBER;
  l_t0    TIMESTAMP := SYSTIMESTAMP;
BEGIN
  pkg_snils.validate_table(
    p_table_name => 'SNILS_BULK_DEMO',
    p_snils_col  => 'SNILS',
    p_result_col => 'SNILS_OK',
    p_processed  => l_cnt,
    p_parallel   => 8,
    p_chunk_size => 20000);
  DBMS_OUTPUT.PUT_LINE('Обработано строк: ' || l_cnt);
  DBMS_OUTPUT.PUT_LINE('Время, сек: ' ||
    EXTRACT(SECOND FROM (SYSTIMESTAMP - l_t0)));
END;
/

-- 4. Смотрим распределение результатов.
SELECT snils_ok, COUNT(*) AS cnt
  FROM snils_bulk_demo
 GROUP BY snils_ok
 ORDER BY snils_ok;

-- Очистка:
-- DROP TABLE snils_bulk_demo PURGE;
