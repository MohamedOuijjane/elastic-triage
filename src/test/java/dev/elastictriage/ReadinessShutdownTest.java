package dev.elastictriage;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.availability.ApplicationAvailability;
import org.springframework.boot.availability.AvailabilityChangeEvent;
import org.springframework.boot.availability.ReadinessState;
import org.springframework.context.ApplicationListener;
import org.springframework.context.ConfigurableApplicationContext;

/** Runs on the JVM only: not supported in a native test image. */
@Tag("jvm-only")
class ReadinessShutdownTest {

  @Test
  void readinessGoesDownDuringShutdown() {
    ConfigurableApplicationContext context =
        SpringApplication.run(ElasticTriageApplication.class, "--server.port=0");
    var availability = context.getBean(ApplicationAvailability.class);
    assertThat(availability.getReadinessState()).isEqualTo(ReadinessState.ACCEPTING_TRAFFIC);

    var states = new java.util.ArrayList<Object>();
    context.addApplicationListener(
        (ApplicationListener<AvailabilityChangeEvent<?>>) event -> states.add(event.getState()));
    context.close();
    assertThat(states).contains(ReadinessState.REFUSING_TRAFFIC);
  }
}
