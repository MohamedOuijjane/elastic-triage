package dev.elastictriage;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;

@SpringBootApplication
@ConfigurationPropertiesScan
public class ElasticTriageApplication {

  public static void main(String[] args) {
    // Logback's own status messages are not JSON; keep them out of the log stream.
    System.setProperty(
        "logback.statusListenerClass", "ch.qos.logback.core.status.NopStatusListener");
    SpringApplication.run(ElasticTriageApplication.class, args);
  }
}
