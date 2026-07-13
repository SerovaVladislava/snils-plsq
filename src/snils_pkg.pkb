CREATE OR REPLACE PACKAGE BODY pkg_snils AS

  -- Номер СНИЛС, начиная с которого действует контрольное число: > 001-001-998.
  c_min_number CONSTANT PLS_INTEGER := 1001998;

  ---------------------------------------------------------------------------
  FUNCTION normalize(p_snils IN VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
    l_clean VARCHAR2(64);
  BEGIN
    IF p_snils IS NULL THEN
      RETURN NULL;
    END IF;
    -- Оставляем только цифры (убираем пробелы, дефисы, точки, NBSP и пр.).
    l_clean := REGEXP_REPLACE(p_snils, '[^0-9]', '');
    IF LENGTH(l_clean) = 11 THEN
      RETURN l_clean;
    END IF;
    RETURN NULL;
  END normalize;

  ---------------------------------------------------------------------------
  FUNCTION control_number(p_digits IN VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
    l_num  VARCHAR2(11);
    l_sum  PLS_INTEGER := 0;
    l_ctrl PLS_INTEGER;
  BEGIN
    IF p_digits IS NULL THEN
      RETURN NULL;
    END IF;
    -- Принимаем как 9-значный номер, так и полную 11-значную строку.
    IF LENGTH(p_digits) = 11 THEN
      l_num := SUBSTR(p_digits, 1, 9);
    ELSIF LENGTH(p_digits) = 9 THEN
      l_num := p_digits;
    ELSE
      RETURN NULL;
    END IF;

    IF NOT REGEXP_LIKE(l_num, '^[0-9]{9}$') THEN
      RETURN NULL;
    END IF;

    -- Веса: первая цифра слева умножается на 9, последняя (9-я) — на 1.
    FOR i IN 1 .. 9 LOOP
      l_sum := l_sum + TO_NUMBER(SUBSTR(l_num, i, 1)) * (10 - i);
    END LOOP;

    l_ctrl := MOD(l_sum, 101);
    IF l_ctrl = 100 THEN
      l_ctrl := 0;
    END IF;

    RETURN LPAD(TO_CHAR(l_ctrl), 2, '0');
  END control_number;

  ---------------------------------------------------------------------------
  -- Внутреннее ядро: возвращает TRUE/FALSE и причину.
  ---------------------------------------------------------------------------
  FUNCTION validate(p_snils  IN  VARCHAR2,
                    p_reason OUT VARCHAR2,
                    p_strict IN  BOOLEAN DEFAULT FALSE) RETURN BOOLEAN IS
    l_norm VARCHAR2(11);
  BEGIN
    p_reason := NULL;

    IF p_snils IS NULL OR TRIM(p_snils) IS NULL THEN
      p_reason := c_null;
      RETURN FALSE;
    END IF;

    -- Проверяем, что кроме допустимых разделителей нет посторонних символов.
    IF REGEXP_LIKE(p_snils, '[^0-9[:space:].-]') THEN
      p_reason := c_nondigit;
      RETURN FALSE;
    END IF;

    l_norm := normalize(p_snils);
    IF l_norm IS NULL THEN
      p_reason := c_len;
      RETURN FALSE;
    END IF;

    -- Номер из одних нулей контрольного числа не имеет и невалиден.
    IF SUBSTR(l_norm, 1, 9) = '000000000' THEN
      p_reason := c_zero;
      RETURN FALSE;
    END IF;

    IF p_strict AND TO_NUMBER(SUBSTR(l_norm, 1, 9)) <= c_min_number THEN
      p_reason := c_below_min;
      RETURN FALSE;
    END IF;

    IF control_number(l_norm) <> SUBSTR(l_norm, 10, 2) THEN
      p_reason := c_checksum;
      RETURN FALSE;
    END IF;

    RETURN TRUE;
  END validate;

  ---------------------------------------------------------------------------
  FUNCTION is_valid(p_snils IN VARCHAR2, p_strict IN BOOLEAN DEFAULT FALSE)
    RETURN BOOLEAN DETERMINISTIC IS
    l_reason VARCHAR2(200);
  BEGIN
    RETURN validate(p_snils, l_reason, p_strict);
  END is_valid;

  ---------------------------------------------------------------------------
  FUNCTION is_valid(p_snils IN NUMBER, p_strict IN BOOLEAN DEFAULT FALSE)
    RETURN BOOLEAN DETERMINISTIC IS
  BEGIN
    IF p_snils IS NULL THEN
      RETURN FALSE;
    END IF;
    -- Число может «потерять» ведущие нули — дополняем слева до 11 цифр.
    RETURN is_valid(LPAD(TO_CHAR(TRUNC(p_snils)), 11, '0'), p_strict);
  END is_valid;

  ---------------------------------------------------------------------------
  FUNCTION is_valid_yn(p_snils IN VARCHAR2, p_strict IN VARCHAR2 DEFAULT 'N')
    RETURN VARCHAR2 DETERMINISTIC IS
  BEGIN
    RETURN CASE WHEN is_valid(p_snils, UPPER(p_strict) = 'Y') THEN 'Y' ELSE 'N' END;
  END is_valid_yn;

  ---------------------------------------------------------------------------
  FUNCTION is_valid_yn(p_snils IN NUMBER, p_strict IN VARCHAR2 DEFAULT 'N')
    RETURN VARCHAR2 DETERMINISTIC IS
  BEGIN
    RETURN CASE WHEN is_valid(p_snils, UPPER(p_strict) = 'Y') THEN 'Y' ELSE 'N' END;
  END is_valid_yn;

  ---------------------------------------------------------------------------
  PROCEDURE assert_valid(p_snils IN VARCHAR2, p_strict IN BOOLEAN DEFAULT FALSE) IS
    l_reason VARCHAR2(200);
  BEGIN
    IF NOT validate(p_snils, l_reason, p_strict) THEN
      RAISE_APPLICATION_ERROR(-20001,
        'Некорректный СНИЛС ''' || p_snils || ''': ' || l_reason);
    END IF;
  END assert_valid;

  ---------------------------------------------------------------------------
  FUNCTION format_snils(p_snils IN VARCHAR2) RETURN VARCHAR2 DETERMINISTIC IS
    l_norm VARCHAR2(11);
  BEGIN
    l_norm := normalize(p_snils);
    IF l_norm IS NULL THEN
      RETURN NULL;
    END IF;
    RETURN SUBSTR(l_norm, 1, 3) || '-' ||
           SUBSTR(l_norm, 4, 3) || '-' ||
           SUBSTR(l_norm, 7, 3) || ' ' ||
           SUBSTR(l_norm, 10, 2);
  END format_snils;

  ---------------------------------------------------------------------------
  FUNCTION check_bulk(p_list IN sys.odcivarchar2list, p_strict IN VARCHAR2 DEFAULT 'N')
    RETURN t_result_tab PIPELINED IS
    l_rec    t_result_rec;
    l_strict BOOLEAN := (UPPER(p_strict) = 'Y');
  BEGIN
    IF p_list IS NULL THEN
      RETURN;
    END IF;
    FOR i IN 1 .. p_list.COUNT LOOP
      l_rec.snils_in   := SUBSTR(p_list(i), 1, 32);
      l_rec.normalized := normalize(p_list(i));
      IF validate(p_list(i), l_rec.reason, l_strict) THEN
        l_rec.is_valid := 'Y';
      ELSE
        l_rec.is_valid := 'N';
      END IF;
      PIPE ROW (l_rec);
    END LOOP;
    RETURN;
  END check_bulk;

  ---------------------------------------------------------------------------
  PROCEDURE validate_table(
    p_table_name IN  VARCHAR2,
    p_snils_col  IN  VARCHAR2,
    p_result_col IN  VARCHAR2,
    p_processed  OUT NUMBER,
    p_parallel   IN  PLS_INTEGER DEFAULT 4,
    p_chunk_size IN  PLS_INTEGER DEFAULT 10000,
    p_strict     IN  VARCHAR2 DEFAULT 'N')
  IS
    l_task    VARCHAR2(30) := 'SNILS_CHK_' || TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3');
    l_tab     VARCHAR2(128) := DBMS_ASSERT.SQL_OBJECT_NAME(p_table_name);
    l_col     VARCHAR2(128) := DBMS_ASSERT.SIMPLE_SQL_NAME(p_snils_col);
    l_res     VARCHAR2(128) := DBMS_ASSERT.SIMPLE_SQL_NAME(p_result_col);
    l_strict  VARCHAR2(1)   := CASE WHEN UPPER(p_strict) = 'Y' THEN 'Y' ELSE 'N' END;
    l_sql     VARCHAR2(4000);
    l_status  NUMBER;
  BEGIN
    -- 1. Создаём задачу параллельного выполнения.
    DBMS_PARALLEL_EXECUTE.CREATE_TASK(l_task);

    -- 2. Разбиваем таблицу на чанки по ROWID.
    DBMS_PARALLEL_EXECUTE.CREATE_CHUNKS_BY_ROWID(
      task_name   => l_task,
      table_owner => SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA'),
      table_name  => l_tab,
      by_row      => TRUE,
      chunk_size  => p_chunk_size);

    -- 3. Оператор, выполняемый в каждом потоке для своего диапазона ROWID.
    --    :start_id / :end_id подставляет DBMS_PARALLEL_EXECUTE.
    l_sql :=
      'UPDATE ' || l_tab || ' t ' ||
      '   SET t.' || l_res || ' = pkg_snils.is_valid_yn(t.' || l_col || ', ''' || l_strict || ''') ' ||
      ' WHERE t.ROWID BETWEEN :start_id AND :end_id';

    -- 4. Запускаем задачу в p_parallel потоков.
    DBMS_PARALLEL_EXECUTE.RUN_TASK(
      task_name      => l_task,
      sql_stmt       => l_sql,
      language_flag  => DBMS_SQL.NATIVE,
      parallel_level => p_parallel);

    l_status := DBMS_PARALLEL_EXECUTE.TASK_STATUS(l_task);

    -- 5. Если остались нераспределённые/сбойные чанки — повторяем один раз.
    IF l_status IN (DBMS_PARALLEL_EXECUTE.FINISHED_WITH_ERROR,
                    DBMS_PARALLEL_EXECUTE.CRASHED) THEN
      DBMS_PARALLEL_EXECUTE.RESUME_TASK(l_task);
      l_status := DBMS_PARALLEL_EXECUTE.TASK_STATUS(l_task);
    END IF;

    -- 6. Число обработанных строк (у которых проставлен результат).
    EXECUTE IMMEDIATE
      'SELECT COUNT(*) FROM ' || l_tab ||
      ' WHERE ' || l_res || ' IN (''Y'',''N'')'
      INTO p_processed;

    -- 7. Убираем задачу.
    DBMS_PARALLEL_EXECUTE.DROP_TASK(l_task);

    IF l_status <> DBMS_PARALLEL_EXECUTE.FINISHED THEN
      RAISE_APPLICATION_ERROR(-20002,
        'Пакетная проверка завершилась со статусом ' || l_status);
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      -- Гарантируем очистку задачи при любой ошибке.
      BEGIN
        DBMS_PARALLEL_EXECUTE.DROP_TASK(l_task);
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
      RAISE;
  END validate_table;

END pkg_snils;
/
