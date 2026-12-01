package dev.elastictriage.adapter.out.telemetry;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.classic.spi.IThrowableProxy;
import ch.qos.logback.classic.spi.ThrowableProxyUtil;
import java.util.Map;
import org.springframework.aot.hint.MemberCategory;
import org.springframework.aot.hint.RuntimeHints;
import org.springframework.aot.hint.RuntimeHintsRegistrar;
import org.springframework.boot.json.JsonWriter;
import org.springframework.boot.logging.structured.StructuredLogFormatter;
import org.springframework.core.env.Environment;

/** One JSON object per line, with the special fields understood by Cloud Logging. */
public class CloudLoggingFormatter implements StructuredLogFormatter<ILoggingEvent> {

  private final JsonWriter<ILoggingEvent> writer;

  public CloudLoggingFormatter(Environment environment) {
    String tracePrefix =
        "projects/" + environment.getProperty("triage.telemetry.project-id", "local") + "/traces/";
    this.writer =
        JsonWriter.<ILoggingEvent>of(
                members -> {
                  members.add("time", event -> event.getInstant().toString());
                  members.add("severity", event -> severity(event.getLevel()));
                  members.add("message", CloudLoggingFormatter::message);
                  members.add("logger", ILoggingEvent::getLoggerName);
                  members.add("thread", ILoggingEvent::getThreadName);
                  members.add("requestId", event -> mdc(event, "requestId")).whenNotNull();
                  members
                      .add("logging.googleapis.com/trace", event -> trace(event, tracePrefix))
                      .whenNotNull();
                  members
                      .add("logging.googleapis.com/spanId", event -> mdc(event, "spanId"))
                      .whenNotNull();
                })
            .withNewLineAtEnd();
  }

  @Override
  public String format(ILoggingEvent event) {
    return writer.writeToString(event);
  }

  private static String severity(Level level) {
    return switch (level.toInt()) {
      case Level.ERROR_INT -> "ERROR";
      case Level.WARN_INT -> "WARNING";
      case Level.INFO_INT -> "INFO";
      default -> "DEBUG";
    };
  }

  /** The stack trace belongs to the message, where Error Reporting looks for it. */
  private static String message(ILoggingEvent event) {
    IThrowableProxy error = event.getThrowableProxy();
    return error == null
        ? event.getFormattedMessage()
        : event.getFormattedMessage() + "\n" + ThrowableProxyUtil.asString(error);
  }

  private static String trace(ILoggingEvent event, String prefix) {
    String traceId = mdc(event, "traceId");
    return traceId == null ? null : prefix + traceId;
  }

  private static String mdc(ILoggingEvent event, String key) {
    Map<String, String> context = event.getMDCPropertyMap();
    return context == null ? null : context.get(key);
  }

  /** The formatter is instantiated by name from configuration. */
  static class Hints implements RuntimeHintsRegistrar {
    @Override
    public void registerHints(RuntimeHints hints, ClassLoader classLoader) {
      hints
          .reflection()
          .registerType(CloudLoggingFormatter.class, MemberCategory.INVOKE_PUBLIC_CONSTRUCTORS);
    }
  }
}
