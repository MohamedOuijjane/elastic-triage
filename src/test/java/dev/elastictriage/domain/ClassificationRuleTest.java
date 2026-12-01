package dev.elastictriage.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class ClassificationRuleTest {

  private static boolean matches(String keyword, String text) {
    return new ClassificationRule(Category.TECHNICAL, keyword, 1)
        .matches(TextNormalizer.normalize(text));
  }

  @Test
  void exposesItsNormalizedKeyword() {
    var rule = new ClassificationRule(Category.BILLING, " Débité ", 3);
    assertThat(rule.keyword()).isEqualTo("debite");
    assertThat(rule.category()).isEqualTo(Category.BILLING);
    assertThat(rule.weight()).isEqualTo(3);
  }

  @ParameterizedTest
  @ValueSource(
      strings = {"bug", "un bug", "(bug)", "d'un bug.", "d’un bug!", "BUG, encore", "bug:bug"})
  void matchesWholeWords(String text) {
    assertThat(matches("bug", text)).isTrue();
  }

  @ParameterizedTest
  @ValueSource(strings = {"debugger", "bugs", "bug2", "2bug", "bugé", ""})
  void doesNotMatchInsideAnotherWord(String text) {
    assertThat(matches("bug", text)).isFalse();
  }

  @Test
  void findsAWholeWordAfterAnInnerOccurrence() {
    assertThat(matches("bug", "debugger puis bug")).isTrue();
  }

  @Test
  void matchesWholePhrasesOnly() {
    assertThat(matches("mot de passe volé", "Mon MOT DE  PASSE VOLÉ hier")).isTrue();
    assertThat(matches("mot de passe volé", "mot de passe oublié")).isFalse();
    assertThat(matches("mot de passe volé", "mot de passe volée")).isFalse();
  }

  @Test
  void treatsRegexCharactersLiterally() {
    assertThat(matches("c++", "erreur en C++ hier")).isTrue();
    assertThat(matches("a.b", "axb")).isFalse();
  }

  @Test
  void rejectsInvalidDefinitions() {
    assertThatIllegalArgumentException()
        .isThrownBy(() -> new ClassificationRule(Category.OTHER, "x", 1));
    assertThatIllegalArgumentException()
        .isThrownBy(() -> new ClassificationRule(Category.BILLING, "  ", 1));
    assertThatIllegalArgumentException()
        .isThrownBy(() -> new ClassificationRule(Category.BILLING, "x", 0));
  }
}
