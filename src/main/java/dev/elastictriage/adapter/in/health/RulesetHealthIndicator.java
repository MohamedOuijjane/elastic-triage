package dev.elastictriage.adapter.in.health;

import dev.elastictriage.application.port.RulesetSource;
import org.springframework.boot.actuate.health.Health;
import org.springframework.boot.actuate.health.HealthIndicator;
import org.springframework.stereotype.Component;

/** Part of the readiness group: no traffic before the ruleset is loaded and compiled. */
@Component("ruleset")
public class RulesetHealthIndicator implements HealthIndicator {

  private final RulesetSource source;

  public RulesetHealthIndicator(RulesetSource source) {
    this.source = source;
  }

  @Override
  public Health health() {
    try {
      return Health.up().withDetail("version", source.ruleset().version()).build();
    } catch (IllegalStateException e) {
      return Health.down().build();
    }
  }
}
