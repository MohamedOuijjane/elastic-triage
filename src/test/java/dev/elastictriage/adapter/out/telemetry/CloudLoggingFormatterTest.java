package dev.elastictriage.adapter.out.telemetry;

import static org.assertj.core.api.Assertions.assertThat;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.LoggerContext;
import ch.qos.logback.classic.spi.LoggingEvent;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.mock.env.MockEnvironment;

class CloudLoggingFormatterTest {

  private final CloudLoggingFormatter formatter =
      new CloudLoggingFormatter(
          new MockEnvironment().withProperty("triage.telemetry.project-id", "my-project"));

  private JsonNode format(Level level, Throwable error, Map<String, String> mdc) throws Exception {
    Logger logger = new LoggerContext().getLogger("some.Logger");
    var event = new LoggingEvent("fqcn", logger, level, "hello \"{}\"\n", error, new Object[] {1});
    event.setMDCPropertyMap(mdc);
    String line = formatter.format(event);
    assertThat(line).endsWith("\n").hasLineCount(1);
    return new ObjectMapper().readTree(line);
  }

  @ParameterizedTest
  @CsvSource({
    "TRACE,DEBUG",
    "DEBUG,DEBUG",
    "INFO,INFO",
    "WARN,WARNING",
    "ERROR,ERROR",
  })
  void mapsLevelsToSeverities(String level, String severity) throws Exception {
    JsonNode json = format(Level.toLevel(level), null, Map.of());
    assertThat(json.get("severity").asText()).isEqualTo(severity);
    assertThat(json.get("message").asText()).isEqualTo("hello \"1\"\n");
    assertThat(json.get("logger").asText()).isEqualTo("some.Logger");
    assertThat(json.get("time").asText()).isNotBlank();
  }

  @Test
  void linksTheLogToItsTrace() throws Exception {
    JsonNode json =
        format(Level.INFO, null, Map.of("traceId", "abc", "spanId", "def", "requestId", "req-1"));
    assertThat(json.get("logging.googleapis.com/trace").asText())
        .isEqualTo("projects/my-project/traces/abc");
    assertThat(json.get("logging.googleapis.com/spanId").asText()).isEqualTo("def");
    assertThat(json.get("requestId").asText()).isEqualTo("req-1");
  }

  @Test
  void omitsTheTraceWhenThereIsNone() throws Exception {
    assertThat(format(Level.INFO, null, Map.of()).has("logging.googleapis.com/trace")).isFalse();
  }

  @Test
  void appendsTheStackTraceToTheMessage() throws Exception {
    JsonNode json = format(Level.ERROR, new IllegalStateException("boom"), Map.of());
    assertThat(json.get("message").asText())
        .contains("java.lang.IllegalStateException: boom")
        .contains("at dev.elastictriage");
  }
}
