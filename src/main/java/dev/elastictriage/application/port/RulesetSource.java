package dev.elastictriage.application.port;

import dev.elastictriage.domain.Ruleset;

/** Provides the active ruleset. */
public interface RulesetSource {

  /**
   * @throws IllegalStateException if the ruleset is not loaded
   */
  Ruleset ruleset();
}
