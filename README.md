# pkg_snils — проверка контрольного числа СНИЛС (Oracle PL/SQL)

Пакет для валидации страхового номера индивидуального лицевого счёта (СНИЛС)
по алгоритму контрольного числа из Постановления Правления ПФ РФ от 31.07.2006
№ 192п ([consultant.ru](http://www.consultant.ru/document/cons_doc_LAW_124607/68ac3b2d1745f9cc7d4332b63c2818ca5d5d20d0/)).

Реализация — на **Oracle PL/SQL**, поскольку задача требует *пакета с
перегруженными функциями* и *многопоточной* пакетной обработки — конструкций,
специфичных для Oracle (пакеты, перегрузка, `DBMS_PARALLEL_EXECUTE`).

## Алгоритм

СНИЛС — 11 цифр: 9 цифр номера + 2 контрольные цифры.

1. Каждая из 9 цифр умножается на её позицию, считая с конца: крайняя левая — на
   9, …, последняя — на 1.
2. Суммируем произведения → `S`.
3. Контрольное число:
   - `S < 100` → `S`;
   - `S = 100` или `101` → `00`;
   - `S > 101` → `S mod 101` (если `100`, то `00`).

   Все случаи сводятся к: `mod(S, 101)`, и если результат `100`, то `0`.
4. Полученные две цифры должны совпасть с контрольными цифрами СНИЛС.

Пример из документа: `112-233-445 95` → `S = 95` → контрольное число `95` ✔.

## Структура

| Файл | Назначение |
|------|------------|
| [src/snils_pkg.pks](src/snils_pkg.pks) | Спецификация пакета |
| [src/snils_pkg.pkb](src/snils_pkg.pkb) | Тело пакета |
| [ddl/example_table_trigger.sql](ddl/example_table_trigger.sql) | Таблица + триггер + виртуальный столбец с CHECK |
| [test/test_snils.sql](test/test_snils.sql) | Автономные тесты |
| [test/demo_parallel.sql](test/demo_parallel.sql) | Демонстрация многопоточной проверки |
| [install.sql](install.sql) | Установочный скрипт |

## Установка

```sql
@install.sql
-- или по отдельности:
@src/snils_pkg.pks
@src/snils_pkg.pkb
```

## Использование

### 1. Предварительная валидация ввода

```sql
-- BOOLEAN (в PL/SQL):
IF pkg_snils.is_valid('112-233-445 95') THEN ... END IF;
IF pkg_snils.is_valid(11223344595)      THEN ... END IF;   -- числовой ввод

-- С причиной невалидности (для форм):
DECLARE
  r VARCHAR2(200);
BEGIN
  IF NOT pkg_snils.validate('112-233-445 96', r) THEN
    DBMS_OUTPUT.PUT_LINE(r);  -- «Не совпадает контрольное число»
  END IF;
END;
```

### 2. В SQL / CHECK / представлениях

`BOOLEAN` в SQL напрямую использовать нельзя, поэтому есть обёртка `is_valid_yn`,
возвращающая `'Y'/'N'`:

```sql
SELECT id, snils, pkg_snils.is_valid_yn(snils) AS ok FROM employees;

-- Проверка списка прямо в SQL (PIPELINED):
SELECT * FROM TABLE(pkg_snils.check_bulk(
  sys.odcivarchar2list('112-233-445 95', '11223344596')));
```

### 3. На стороне БД (триггер)

CHECK-ограничение в Oracle не может вызывать PL/SQL-функцию, поэтому целостность
обеспечивается **триггером** `BEFORE INSERT/UPDATE`, вызывающим
`pkg_snils.assert_valid` (см. [ddl/example_table_trigger.sql](ddl/example_table_trigger.sql)).
Альтернатива — **виртуальный столбец** `is_valid_yn(...)` + `CHECK (... = 'Y')`.

### 4. Многопоточная пакетная проверка

`validate_table` разбивает таблицу на чанки по `ROWID` и параллельно проставляет
результат через `DBMS_PARALLEL_EXECUTE`:

```sql
DECLARE
  n NUMBER;
BEGIN
  pkg_snils.validate_table(
    p_table_name => 'EMPLOYEES',
    p_snils_col  => 'SNILS',
    p_result_col => 'SNILS_OK',
    p_processed  => n,
    p_parallel   => 8);      -- 8 потоков
END;
/
```

Требуется привилегия `CREATE JOB`. Демонстрация на 200 000 строк — в
[test/demo_parallel.sql](test/demo_parallel.sql).

## Обзор API

| Подпрограмма | Описание |
|--------------|----------|
| `normalize(varchar2) → varchar2` | Оставляет только цифры; 11 цифр или `NULL` |
| `control_number(varchar2) → varchar2` | Контрольное число по 9/11-значной строке |
| `is_valid(varchar2 [, strict]) → boolean` | Проверка строки |
| `is_valid(number [, strict]) → boolean` | Проверка числа (перегрузка) |
| `is_valid_yn(varchar2\|number [, 'Y'/'N']) → 'Y'/'N'` | SQL-обёртка |
| `validate(in, out reason [, strict]) → boolean` | Проверка + причина |
| `assert_valid(varchar2 [, strict])` | Бросает `ORA-20001` при ошибке (для триггеров) |
| `format_snils(varchar2) → varchar2` | Формат `XXX-XXX-XXX YY` |
| `check_bulk(odcivarchar2list) → table` | PIPELINED-проверка списка в SQL |
| `validate_table(...)` | Многопоточная проверка таблицы |

### Строгий режим (`p_strict`)

По правилам ПФР контрольное число действует только для номеров **больше
001-001-998**. Флаг `p_strict` (по умолчанию выключен) дополнительно требует
`номер > 001-001-998`. Все функции детерминированы (`DETERMINISTIC`), что
позволяет использовать их в виртуальных столбцах и функциональных индексах.

## Тесты

```sql
SET SERVEROUTPUT ON
@test/test_snils.sql
```
