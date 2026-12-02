package dev.elastictriage.adapter.out.rules;

import static org.assertj.core.api.Assertions.assertThat;

import dev.elastictriage.domain.Category;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.context.annotation.Configuration;

/** Runs on the JVM only: not supported in a native test image. */
@Tag("jvm-only")
class TriagePropertiesTest {

  @Configuration
  @EnableConfigurationProperties(TriageProperties.class)
  static class TestConfig {}

  private final ApplicationContextRunner runner =
      new ApplicationContextRunner()
          .withUserConfiguration(TestConfig.class)
          .withPropertyValues(
              "triage.rules.version=v1",
              "triage.rules.categories.security[0].keyword=hack",
              "triage.rules.categories.security[0].weight=5",
              "triage.rules.categories.billing[0].keyword=facture",
              "triage.rules.categories.billing[0].weight=3",
              "triage.rules.categories.technical[0].keyword=bug",
              "triage.rules.categories.technical[0].weight=3");

  @Test
  void bindsValidConfigurationWithCpuCostOffByDefault() {
    runner.run(context -> {
      var properties = context.getBean(TriageProperties.class);
      assertThat(properties.cpuCost().iterations()).isZero();
      assertThat(properties.rules().categories().get(Category.BILLING))
          .containsExactly(new TriageProperties.Keyword("facture", 3));
    });
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "triage.rules.version=",
        "triage.rules.categories.security[0].weight=0",
        "triage.rules.categories.security[0].keyword= ",
        "triage.rules.categories.other[0].keyword=x",
        "triage.cpu-cost.iterations=-1"
      })
  void invalidConfigurationFailsAtStartup(String property) {
    runner.withPropertyValues(property).run(context -> assertThat(context).hasFailed());
  }

  @Test
  void missingRulesFailAtStartup() {
    new ApplicationContextRunner()
        .withUserConfiguration(TestConfig.class)
        .run(context -> assertThat(context).hasFailed());
  }

  @Test
  void aMissingCategoryFailsAtStartup() {
    new ApplicationContextRunner()
        .withUserConfiguration(TestConfig.class)
        .withPropertyValues(
            "triage.rules.version=v1",
            "triage.rules.categories.security[0].keyword=hack",
            "triage.rules.categories.security[0].weight=5")
        .run(context -> assertThat(context).hasFailed());
  }
}
