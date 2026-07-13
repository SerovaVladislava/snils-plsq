--------------------------------------------------------------------------------
-- Установка пакета pkg_snils. Запуск из sqlplus/SQLcl:  @install.sql
--------------------------------------------------------------------------------
PROMPT === Установка pkg_snils ===
@@src/snils_pkg.pks
@@src/snils_pkg.pkb

PROMPT === Проверка статуса объектов ===
SELECT object_name, object_type, status
  FROM user_objects
 WHERE object_name = 'PKG_SNILS'
 ORDER BY object_type;

PROMPT === Готово. Для тестов: @test/test_snils.sql ===
