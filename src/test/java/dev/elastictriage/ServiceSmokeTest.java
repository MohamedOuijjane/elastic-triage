package dev.elastictriage;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.stream.Stream;
import java.util.stream.StreamSupport;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.MethodSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;

/** Runs the whole service, with the shipped ruleset, on a real port. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class ServiceSmokeTest {

  private static final ObjectMapper JSON = new ObjectMapper();
  private static final HttpClient CLIENT = HttpClient.newHttpClient();

  @LocalServerPort private int port;

  static Stream<JsonNode> cases() throws IOException {
    try (InputStream in =
        ServiceSmokeTest.class.getResourceAsStream("/cases/classification-cases.json")) {
      JsonNode cases = JSON.readTree(in);
      assertThat(cases).isNotEmpty();
      return StreamSupport.stream(cases.spliterator(), false);
    }
  }

  @ParameterizedTest
  @MethodSource("cases")
  void classifiesTheReferenceCases(JsonNode testCase) throws Exception {
    var response =
        post(
            "/api/v1/tickets/classify",
            HttpRequest.BodyPublishers.ofString(testCase.get("input").toString()));
    assertThat(response.statusCode()).isEqualTo(200);
    assertThat(JSON.readTree(response.body()).get("category"))
        .isEqualTo(testCase.get("expectedCategory"));
  }

  @Test
  void classifiesABatch() throws Exception {
    var tickets = JSON.createArrayNode();
    cases().forEach(testCase -> tickets.add(testCase.get("input")));
    var body = JSON.createObjectNode().set("tickets", tickets).toString();
    var response =
        post("/api/v1/tickets/classify:batch", HttpRequest.BodyPublishers.ofString(body));
    assertThat(response.statusCode()).isEqualTo(200);
    assertThat(JSON.readTree(response.body()).get("results")).hasSize(tickets.size());
  }

  @Test
  void rejectsAStreamedPayloadThatIsTooLarge() throws Exception {
    byte[] padding = new byte[5 * 1024 * 1024];
    java.util.Arrays.fill(padding, (byte) ' ');
    var response =
        post(
            "/api/v1/tickets/classify",
            HttpRequest.BodyPublishers.ofInputStream(() -> new ByteArrayInputStream(padding)));
    assertThat(response.statusCode()).isEqualTo(413);
    assertThat(response.headers().firstValue("Content-Type")).hasValue("application/problem+json");
  }

  @ParameterizedTest
  @ValueSource(strings = {"/healthz", "/readyz"})
  void probesAreUp(String path) throws Exception {
    var response = get(path);
    assertThat(response.statusCode()).isEqualTo(200);
    assertThat(response.body()).contains("\"UP\"");
  }

  @ParameterizedTest
  @ValueSource(strings = {"/actuator", "/actuator/env", "/actuator/info", "/actuator/metrics"})
  void otherActuatorEndpointsAreNotExposed(String path) throws Exception {
    assertThat(get(path).statusCode()).isEqualTo(404);
  }

  @Test
  void publishesTheOpenApiDocument() throws Exception {
    JsonNode spec = JSON.readTree(get("/v3/api-docs").body());
    JsonNode operation = spec.at("/paths/~1api~1v1~1tickets~1classify/post");
    assertThat(operation.at("/requestBody/content/application~1json/examples")).isNotEmpty();
    assertThat(operation.at("/responses/200/content/application~1json/examples")).isNotEmpty();
    assertThat(operation.at("/responses/400/content/application~1problem+json/examples"))
        .isNotEmpty();
    assertThat(spec.at("/paths/~1api~1v1~1tickets~1classify:batch/post").isMissingNode()).isFalse();
    assertThat(get("/swagger-ui.html").statusCode()).isLessThan(400);
  }

  private HttpResponse<String> get(String path) throws Exception {
    return CLIENT.send(
        HttpRequest.newBuilder(uri(path)).build(), HttpResponse.BodyHandlers.ofString());
  }

  private HttpResponse<String> post(String path, HttpRequest.BodyPublisher body) throws Exception {
    return CLIENT.send(
        HttpRequest.newBuilder(uri(path))
            .header("Content-Type", "application/json")
            .POST(body)
            .build(),
        HttpResponse.BodyHandlers.ofString());
  }

  private URI uri(String path) {
    return URI.create("http://localhost:" + port + path);
  }
}
