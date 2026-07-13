--------------------------------------------------------------------------------
-- Автономные тесты pkg_snils (без внешних фреймворков, вывод в DBMS_OUTPUT).
-- Запуск:  SET SERVEROUTPUT ON;  @test/test_snils.sql
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED

DECLARE
  l_pass PLS_INTEGER := 0;
  l_fail PLS_INTEGER := 0;

  PROCEDURE chk(p_name IN VARCHAR2, p_actual IN BOOLEAN, p_expect IN BOOLEAN) IS
  BEGIN
    IF NVL(p_actual, NOT p_expect) = p_expect THEN
      l_pass := l_pass + 1;
    ELSE
      l_fail := l_fail + 1;
      DBMS_OUTPUT.PUT_LINE('  FAIL: ' || p_name ||
        ' (ожидалось ' || CASE WHEN p_expect THEN 'TRUE' ELSE 'FALSE' END || ')');
    END IF;
  END;

  PROCEDURE chk_eq(p_name IN VARCHAR2, p_actual IN VARCHAR2, p_expect IN VARCHAR2) IS
  BEGIN
    IF NVL(p_actual, '<null>') = NVL(p_expect, '<null>') THEN
      l_pass := l_pass + 1;
    ELSE
      l_fail := l_fail + 1;
      DBMS_OUTPUT.PUT_LINE('  FAIL: ' || p_name ||
        ' -> получено «' || p_actual || '», ожидалось «' || p_expect || '»');
    END IF;
  END;
BEGIN
  DBMS_OUTPUT.PUT_LINE('=== pkg_snils tests ===');

  -- Контрольное число (официальный пример из документа ПФР).
  chk_eq('control_number(112233445)=95', pkg_snils.control_number('112233445'), '95');
  chk_eq('control_number(11 цифр)=95',   pkg_snils.control_number('11223344595'), '95');

  -- Нормализация.
  chk_eq('normalize форматированного', pkg_snils.normalize('112-233-445 95'), '11223344595');
  chk_eq('normalize с мусором длины',  pkg_snils.normalize('112-233-445'),    NULL);
  chk_eq('format_snils',               pkg_snils.format_snils('11223344595'), '112-233-445 95');

  -- Валидные значения (контрольное число совпадает).
  chk('valid 112-233-445 95', pkg_snils.is_valid('112-233-445 95'), TRUE);
  chk('valid 11223344595',    pkg_snils.is_valid('11223344595'),    TRUE);
  chk('valid 08765430300',    pkg_snils.is_valid('08765430300'),    TRUE);
  chk('valid 12345678964',    pkg_snils.is_valid('12345678964'),    TRUE);

  -- Числовой ввод (ведущие нули восстанавливаются).
  chk('valid NUMBER 8765430300', pkg_snils.is_valid(8765430300),  TRUE);
  chk('valid NUMBER 11223344595', pkg_snils.is_valid(11223344595), TRUE);

  -- Невалидные значения.
  chk('invalid checksum 96',   pkg_snils.is_valid('11223344596'), FALSE);
  chk('invalid длина',         pkg_snils.is_valid('1122334459'),  FALSE);
  chk('invalid буквы',         pkg_snils.is_valid('1122334459X'), FALSE);
  chk('invalid NULL',          pkg_snils.is_valid(CAST(NULL AS VARCHAR2)), FALSE);
  chk('invalid все нули',      pkg_snils.is_valid('00000000000'), FALSE);

  -- Строгий режим (> 001-001-998).
  chk('strict 00100199864 (=min) невалиден', pkg_snils.is_valid('00100199864', TRUE),  FALSE);
  chk('strict 00100199965 (>min) валиден',   pkg_snils.is_valid('00100199965', TRUE),  TRUE);
  chk('нестрого 00100199864 валиден',        pkg_snils.is_valid('00100199864', FALSE), TRUE);

  -- 'Y'/'N' обёртки.
  chk_eq('is_valid_yn valid', pkg_snils.is_valid_yn('112-233-445 95'), 'Y');
  chk_eq('is_valid_yn bad',   pkg_snils.is_valid_yn('11223344596'),    'N');

  DBMS_OUTPUT.PUT_LINE('=== Итог: PASS=' || l_pass || ' FAIL=' || l_fail || ' ===');
  IF l_fail > 0 THEN
    RAISE_APPLICATION_ERROR(-20099, 'Есть проваленные тесты: ' || l_fail);
  END IF;
END;
/

-- Проверка PIPELINED-варианта прямо в SQL.
SELECT snils_in, normalized, is_valid, reason
  FROM TABLE(pkg_snils.check_bulk(
         sys.odcivarchar2list('112-233-445 95', '11223344596', 'abc', '08765430300')));
