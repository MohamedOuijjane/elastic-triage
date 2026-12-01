package dev.elastictriage.domain;

import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Pattern;

/** Canonical text form used on both keywords and tickets. */
final class TextNormalizer {

  private static final Pattern DIACRITICS = Pattern.compile("\\p{M}+");
  private static final Pattern WHITESPACE = Pattern.compile("[\\s\\p{Z}]+");

  private TextNormalizer() {}

  /** Lowercases, strips diacritics, collapses whitespace runs to one space and trims. */
  static String normalize(String text) {
    String decomposed = Normalizer.normalize(text, Normalizer.Form.NFD);
    String unaccented = DIACRITICS.matcher(decomposed).replaceAll("");
    return WHITESPACE.matcher(unaccented).replaceAll(" ").strip().toLowerCase(Locale.ROOT);
  }
}
