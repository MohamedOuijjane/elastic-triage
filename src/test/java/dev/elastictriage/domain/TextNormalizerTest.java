package dev.elastictriage.domain;

import static org.assertj.core.api.Assertions.assertThat;

import java.text.Normalizer;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class TextNormalizerTest {

  @ParameterizedTest
  @CsvSource({"DÉBITÉ,debite", "prélèvement,prelevement", "Ça,ca", "hack,hack", "'',''"})
  void lowercasesAndStripsAccents(String input, String expected) {
    assertThat(TextNormalizer.normalize(input)).isEqualTo(expected);
  }

  @Test
  void handlesDecomposedText() {
    String decomposed = Normalizer.normalize("débité", Normalizer.Form.NFD);
    assertThat(TextNormalizer.normalize(decomposed)).isEqualTo("debite");
  }

  @Test
  void collapsesAndTrimsEveryKindOfWhitespace() {
    assertThat(TextNormalizer.normalize("  ne \n\t fonctionne pas "))
        .isEqualTo("ne fonctionne pas");
  }
}
