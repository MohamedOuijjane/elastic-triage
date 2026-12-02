package dev.elastictriage.adapter.out.telemetry;

import static org.assertj.core.api.Assertions.assertThat;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class MetadataTokenSourceTest {

  private final AtomicInteger calls = new AtomicInteger();
  private volatile int status = 200;
  private volatile String flavor;
  private HttpServer server;
  private MetadataTokenSource source;

  @BeforeEach
  void startServer() throws Exception {
    server = HttpServer.create(new InetSocketAddress("localhost", 0), 0);
    server.createContext(
        "/token",
        exchange -> {
          flavor = exchange.getRequestHeaders().getFirst("Metadata-Flavor");
          byte[] body =
              ("{\"access_token\":\"t" + calls.incrementAndGet() + "\",\"expires_in\":3599}")
                  .getBytes(StandardCharsets.UTF_8);
          exchange.sendResponseHeaders(status, body.length);
          exchange.getResponseBody().write(body);
          exchange.close();
        });
    server.start();
    source =
        new MetadataTokenSource(
            URI.create("http://localhost:" + server.getAddress().getPort() + "/token"));
  }

  @AfterEach
  void stopServer() {
    server.stop(0);
  }

  @Test
  void fetchesAndCachesTheToken() {
    assertThat(source.authorizationHeader()).containsEntry("Authorization", "Bearer t1");
    assertThat(source.authorizationHeader()).containsEntry("Authorization", "Bearer t1");
    assertThat(calls).hasValue(1);
    assertThat(flavor).isEqualTo("Google");
  }

  @Test
  void sendsNoHeaderWhenTheTokenIsUnavailable() {
    status = 500;
    assertThat(source.authorizationHeader()).isEmpty();
  }
}
