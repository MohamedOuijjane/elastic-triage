package dev.elastictriage.adapter.out.telemetry;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/** Access tokens of the runtime service account, from the metadata server. */
class MetadataTokenSource {

  private static final Logger LOG = LoggerFactory.getLogger(MetadataTokenSource.class);
  private static final Duration MARGIN = Duration.ofMinutes(5);
  private static final Duration TIMEOUT = Duration.ofSeconds(2);

  private final HttpClient http = HttpClient.newBuilder().connectTimeout(TIMEOUT).build();
  private final ObjectMapper json = new ObjectMapper();
  private final HttpRequest request;
  private String token;
  private Instant refreshAt = Instant.MIN;

  MetadataTokenSource(URI uri) {
    this.request =
        HttpRequest.newBuilder(uri).timeout(TIMEOUT).header("Metadata-Flavor", "Google").build();
  }

  /** The Authorization header, or nothing when no token is available. */
  synchronized Map<String, String> authorizationHeader() {
    if (Instant.now().isAfter(refreshAt)) {
      refresh();
    }
    return token == null ? Map.of() : Map.of("Authorization", "Bearer " + token);
  }

  private void refresh() {
    try {
      HttpResponse<String> response = http.send(request, HttpResponse.BodyHandlers.ofString());
      if (response.statusCode() != 200) {
        LOG.warn("Metadata server answered {}", response.statusCode());
        return;
      }
      JsonNode body = json.readTree(response.body());
      token = body.get("access_token").asText();
      refreshAt = Instant.now().plusSeconds(body.get("expires_in").asLong()).minus(MARGIN);
    } catch (IOException e) {
      LOG.warn("Metadata server unreachable: {}", e.toString());
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
    }
  }
}
