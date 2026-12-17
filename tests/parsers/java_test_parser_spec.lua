local MiniTest = require('mini.test')
local JavaTestParser = require('maven.parsers.java_test_parser')
local eq = MiniTest.expect.equality

local T = MiniTest.new_set()

local function lines(text)
    return vim.split(text, '\n')
end

local junit5 = [[
package com.example;

import org.junit.jupiter.api.Test;

class FooTest {

  @Test
  void shouldSave() {
  }

  @ParameterizedTest
  @ValueSource(strings = { "a", "b" })
  void shouldParse(String value) {
  }

  @RepeatedTest(3)
  public void shouldRepeat() {}

  @TestFactory
  Stream<DynamicTest> dynamicTests() {
    return Stream.empty();
  }

  private void helper() {
  }
}
]]

T['parse JUnit 5 tests with mixed annotations'] = function()
    local result = JavaTestParser.parse(lines(junit5), '/project/src/test/java/FooTest.java')
    eq(result.class_name, 'FooTest')
    eq(result.methods, { 'shouldSave', 'shouldParse', 'shouldRepeat', 'dynamicTests' })
end

T['parse JUnit 4 test with annotation arguments'] = function()
    local source = [[
public class BarTest {
  @Test(expected = IllegalStateException.class)
  public void shouldFail() throws Exception {
  }
}
]]
    local result = JavaTestParser.parse(lines(source), 'BarTest.java')
    eq(result.class_name, 'BarTest')
    eq(result.methods, { 'shouldFail' })
end

T['parse annotation and method on the same line'] = function()
    local source = [[
class InlineTest {
  @Test void first() {}
  @Test @DisplayName("second (with parens)") void second() {}
}
]]
    local result = JavaTestParser.parse(lines(source), 'InlineTest.java')
    eq(result.methods, { 'first', 'second' })
end

T['skip annotations between @Test and the method'] = function()
    local source = [[
class ExtraTest {
  @Test
  @DisplayName("does a thing")
  @Timeout(5)

  void doesAThing() {
  }
}
]]
    local result = JavaTestParser.parse(lines(source), 'ExtraTest.java')
    eq(result.methods, { 'doesAThing' })
end

T['return nil when there are no tests'] = function()
    local source = [[
class Service {
  @Override
  public String toString() { return ""; }
}
]]
    eq(JavaTestParser.parse(lines(source), 'Service.java'), nil)
end

T['return nil for non java files'] = function()
    eq(JavaTestParser.parse(lines(junit5), 'FooTest.kt'), nil)
    eq(JavaTestParser.parse(lines(junit5), ''), nil)
end

local nested_source = [[
class FooTest {
  @Test
  void outer() {}

  @Nested
  class WhenEmpty {
    @Test
    void isEmpty() {}

    @Nested
    @DisplayName("and then { something")
    class AndThen {
      @Test void deep() {}
    }
  }

  @Nested class WhenFull {
    @ParameterizedTest
    @ValueSource(strings = { "}", "{" })
    void isFull(String s) {}
  }

  static class Helper {
    @Test
    void notRunnable() {}
  }

  @Test
  void last() {}
}
]]

T['parse @Nested classes'] = function()
    local result = JavaTestParser.parse(lines(nested_source), 'FooTest.java')
    eq(result.class_name, 'FooTest')
    eq(result.display_name, 'FooTest')
    eq(result.methods, { 'outer', 'last' })
    eq(#result.nested, 2)
    local empty = result.nested[1]
    eq(empty.class_name, 'FooTest$WhenEmpty')
    eq(empty.display_name, 'FooTest.WhenEmpty')
    eq(empty.methods, { 'isEmpty' })
    eq(empty.nested[1].class_name, 'FooTest$WhenEmpty$AndThen')
    eq(empty.nested[1].methods, { 'deep' })
    eq(result.nested[2].class_name, 'FooTest$WhenFull')
    eq(result.nested[2].methods, { 'isFull' })
end

T['ignore braces, class and annotations in comments and strings'] = function()
    local source = [[
class CommentTest {
  // class Fake { @Test void a() {}
  /* @Nested
     class AlsoFake { */
  @Test(expected = IllegalStateException.class)
  void real() {
    String s = "} class X {";
    char c = '{';
    String t = """
        }}} class Y {
        """;
  }

  @Nested
  class Inner {
    @Test void inner() {}
  }
}
]]
    local result = JavaTestParser.parse(lines(source), 'CommentTest.java')
    eq(result.methods, { 'real' })
    eq(#result.nested, 1)
    eq(result.nested[1].class_name, 'CommentTest$Inner')
    eq(result.nested[1].methods, { 'inner' })
end

T['flat classes have no nested classes'] = function()
    local result = JavaTestParser.parse(lines(junit5), 'FooTest.java')
    eq(result.nested, {})
end

T['record line ranges of classes and test methods'] = function()
    local source = [[
class RangeTest {
  @Test
  @DisplayName("braces { in } strings")
  void multi() {
    if (true) {
    }
  }

  @ParameterizedTest @ValueSource(strings = { "a" }) void inline(String s) { }

  @Nested
  class Inner {
    @Test void x() {}
  }
}
]]
    local result = JavaTestParser.parse(lines(source), 'RangeTest.java')
    eq(result.range, { start = 1, finish = 15 })
    eq(result.method_ranges.multi, { start = 2, finish = 7 })
    eq(result.method_ranges.inline, { start = 9, finish = 9 })
    eq(result.nested[1].range, { start = 12, finish = 14 })
    eq(result.nested[1].method_ranges.x, { start = 13, finish = 13 })
end

return T
