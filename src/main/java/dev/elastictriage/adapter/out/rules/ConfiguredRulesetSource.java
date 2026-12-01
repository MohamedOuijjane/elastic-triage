package dev.elastictriage.adapter.out.rules;

import dev.elastictriage.application.port.RulesetSource;
import dev.elastictriage.domain.ClassificationRule;
import dev.elastictriage.domain.Ruleset;
import java.util.List;
import org.springframework.stereotype.Component;

/** Compiles the ruleset once, at startup, from {@link TriageProperties}. */
@Component
public class ConfiguredRulesetSource implements RulesetSource {

  private final Ruleset ruleset;

  public ConfiguredRulesetSource(TriageProperties properties) {
    TriageProperties.Rules rules = properties.rules();
    List<ClassificationRule> compiled =
        rules.categories().entrySet().stream()
            .flatMap(entry ->
                entry.getValue().stream()
                    .map(rule ->
                        new ClassificationRule(entry.getKey(), rule.keyword(), rule.weight())))
            .toList();
    this.ruleset = new Ruleset(rules.version(), compiled);
  }

  @Override
  public Ruleset ruleset() {
    return ruleset;
  }
}
