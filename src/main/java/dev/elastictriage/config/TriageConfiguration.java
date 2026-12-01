package dev.elastictriage.config;

import dev.elastictriage.adapter.out.rules.TriageProperties;
import dev.elastictriage.application.ClassifyTicketUseCase;
import dev.elastictriage.application.CpuCost;
import dev.elastictriage.application.port.ClassificationTelemetry;
import dev.elastictriage.application.port.RulesetSource;
import dev.elastictriage.domain.Classifier;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Info;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** Wires the framework-free core. */
@Configuration(proxyBeanMethods = false)
class TriageConfiguration {

  @Bean
  ClassifyTicketUseCase classifyTicketUseCase(
      RulesetSource source, ClassificationTelemetry telemetry, TriageProperties properties) {
    return new ClassifyTicketUseCase(
        new Classifier(source.ruleset()),
        telemetry,
        new CpuCost(properties.cpuCost().iterations()));
  }

  @Bean
  OpenAPI openApi() {
    return new OpenAPI().info(new Info().title("Elastic Triage API").version("v1"));
  }
}
