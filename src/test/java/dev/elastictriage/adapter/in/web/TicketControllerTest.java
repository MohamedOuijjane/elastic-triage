package dev.elastictriage.adapter.in.web;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import dev.elastictriage.application.ClassifyTicketUseCase;
import dev.elastictriage.domain.Category;
import dev.elastictriage.domain.Classification;
import dev.elastictriage.domain.Ticket;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;

@WebMvcTest(TicketController.class)
class TicketControllerTest {

  private static final String URL = "/api/v1/tickets/classify";
  private static final ObjectMapper READER = new ObjectMapper();

  @Autowired private MockMvc mvc;
  @Autowired private ObjectMapper json;
  @Autowired private StubUseCase useCase;

  /** Answers a fixed classification, or fails on demand. */
  static class StubUseCase extends ClassifyTicketUseCase {

    private RuntimeException failure;

    StubUseCase() {
      super(null, null, null);
    }

    @Override
    public Classification classify(Ticket ticket) {
      if (failure != null) {
        throw failure;
      }
      return new Classification(Category.BILLING, 1.0, List.of("facture", "debite"), "v1");
    }
  }

  @TestConfiguration
  static class Stubs {

    @Bean
    StubUseCase useCase() {
      return new StubUseCase();
    }
  }

  @AfterEach
  void reset() {
    useCase.failure = null;
  }

  private static Map<String, Object> validTicket() {
    Map<String, Object> ticket = new HashMap<>();
    ticket.put("id", "T-001");
    ticket.put("subject", "Facture en double");
    ticket.put("body", "J'ai été débité deux fois ce mois-ci");
    return ticket;
  }

  private static JsonNode body(MvcResult result) throws Exception {
    return READER.readTree(result.getResponse().getContentAsByteArray());
  }

  private static void hasGeneratedRequestId(MvcResult result) {
    assertThat(result.getResponse().getHeader("X-Request-Id")).matches("[0-9a-f-]{36}");
  }

  private ResultActions send(String url, Object ticket) throws Exception {
    return mvc.perform(
        post(url)
            .contentType(MediaType.APPLICATION_JSON)
            .header("Accept-Language", "fr")
            .content(json.writeValueAsBytes(ticket)));
  }

  private static ResultActions expectProblem(ResultActions result, int status, String type)
      throws Exception {
    return result
        .andExpect(status().is(status))
        .andExpect(content().contentType(MediaType.APPLICATION_PROBLEM_JSON))
        .andExpect(jsonPath("$.type").value("urn:elastic-triage:problem:" + type))
        .andExpect(jsonPath("$.title").isNotEmpty())
        .andExpect(jsonPath("$.status").value(status))
        .andExpect(jsonPath("$.detail").isNotEmpty())
        .andExpect(jsonPath("$.instance").isNotEmpty())
        .andExpect(jsonPath("$.trace").doesNotExist());
  }

  private static void expectFieldError(ResultActions result, String field, String message)
      throws Exception {
    expectProblem(result, 400, "validation")
        .andExpect(response -> assertThat(body(response).get("errors")).hasSize(1))
        .andExpect(jsonPath("$.errors[0].field").value(field))
        .andExpect(jsonPath("$.errors[0].message").value(message));
  }

  @ParameterizedTest
  @ValueSource(strings = {URL, "/tickets/classify"})
  void classifiesAValidTicket(String url) throws Exception {
    send(url, validTicket())
        .andExpect(status().isOk())
        .andExpect(
            content()
                .json(
                    """
                    {"id": "T-001", "category": "BILLING", "confidence": 1.0,
                     "matchedRules": ["facture", "debite"], "rulesetVersion": "v1"}
                    """,
                    org.springframework.test.json.JsonCompareMode.STRICT));
  }

  @ParameterizedTest
  @ValueSource(strings = {"id", "subject", "body"})
  void rejectsAMissingField(String field) throws Exception {
    var ticket = validTicket();
    ticket.remove(field);
    expectFieldError(send(URL, ticket), field, "must not be blank");
  }

  @ParameterizedTest
  @ValueSource(strings = {"id", "subject", "body"})
  void rejectsABlankField(String field) throws Exception {
    var ticket = validTicket();
    ticket.put(field, "  ");
    expectFieldError(send(URL, ticket), field, "must not be blank");
  }

  @ParameterizedTest
  @CsvSource({"id,64", "subject,200", "body,5000"})
  void enforcesTheMaximumLength(String field, int max) throws Exception {
    var ticket = validTicket();
    ticket.put(field, "a".repeat(max));
    send(URL, ticket).andExpect(status().isOk());
    ticket.put(field, "a".repeat(max + 1));
    expectFieldError(send(URL, ticket), field, "must be at most " + max + " characters");
  }

  @Test
  void listsEveryInvalidFieldInAStableOrder() throws Exception {
    expectProblem(send(URL, Map.of()), 400, "validation")
        .andExpect(response -> assertThat(body(response).get("errors")).hasSize(3))
        .andExpect(jsonPath("$.errors[0].field").value("body"))
        .andExpect(jsonPath("$.errors[1].field").value("id"))
        .andExpect(jsonPath("$.errors[2].field").value("subject"));
  }

  @ParameterizedTest
  @ValueSource(strings = {"{\"id\":", "", "not json", "[]", "{\"id\": {}}"})
  void rejectsMalformedJson(String payload) throws Exception {
    expectProblem(
        mvc.perform(post(URL).contentType(MediaType.APPLICATION_JSON).content(payload)),
        400,
        "malformed-request");
  }

  @Test
  void rejectsAWrongContentType() throws Exception {
    expectProblem(
        mvc.perform(post(URL).contentType(MediaType.TEXT_PLAIN).content("x")),
        415,
        "unsupported-media-type");
  }

  @Test
  void rejectsAWrongMethod() throws Exception {
    expectProblem(mvc.perform(get(URL)), 405, "method-not-allowed")
        .andExpect(header().string("Allow", "POST"));
  }

  @Test
  void reportsAnUnknownPath() throws Exception {
    expectProblem(mvc.perform(get("/nowhere")), 404, "not-found");
  }

  @Test
  void hidesTheCauseOfAnUnexpectedError() throws Exception {
    useCase.failure = new IllegalStateException("secret detail");
    var body =
        expectProblem(send(URL, validTicket()), 500, "internal-error")
            .andReturn()
            .getResponse()
            .getContentAsString();
    assertThat(body).doesNotContain("secret detail", "IllegalStateException");
  }

  @Test
  void echoesTheRequestId() throws Exception {
    mvc.perform(
            post(URL)
                .contentType(MediaType.APPLICATION_JSON)
                .header("X-Request-Id", "req-42")
                .content(json.writeValueAsBytes(validTicket())))
        .andExpect(header().string("X-Request-Id", "req-42"));
  }

  @ParameterizedTest
  @ValueSource(strings = {"", "a b", "évil", "{\"x\":1}"})
  void replacesAnUnsafeRequestId(String requestId) throws Exception {
    mvc.perform(get("/nowhere").header("X-Request-Id", requestId))
        .andExpect(TicketControllerTest::hasGeneratedRequestId);
  }

  @Test
  void replacesATooLongRequestId() throws Exception {
    mvc.perform(get("/nowhere").header("X-Request-Id", "a".repeat(65)))
        .andExpect(TicketControllerTest::hasGeneratedRequestId);
  }

  @Test
  void generatesARequestId() throws Exception {
    mvc.perform(get("/nowhere")).andExpect(TicketControllerTest::hasGeneratedRequestId);
  }

  @Test
  void rejectsAPayloadThatDeclaresTooManyBytes() throws Exception {
    expectProblem(
        mvc.perform(
            post(URL)
                .contentType(MediaType.APPLICATION_JSON)
                .content(new byte[PayloadLimitFilter.MAX_BYTES + 1])),
        413,
        "payload-too-large");
  }

  @Test
  void classifiesABatchInOrderWithPerItemErrors() throws Exception {
    var invalid = validTicket();
    invalid.put("id", "T-002");
    invalid.remove("subject");
    var items = new java.util.ArrayList<Object>();
    items.add(validTicket());
    items.add(invalid);
    items.add(null);
    send(URL + ":batch", Map.of("tickets", items))
        .andExpect(status().isOk())
        .andExpect(
            content()
                .json(
                    """
                    {"results": [
                      {"result": {"id": "T-001", "category": "BILLING",
                        "confidence": 1.0, "matchedRules": ["facture", "debite"],
                        "rulesetVersion": "v1"}},
                      {
                        "errors": [{"field": "subject", "message": "must not be blank"}]},
                      {"errors": [{"field": "ticket", "message": "must not be null"}]}
                    ]}
                    """,
                    org.springframework.test.json.JsonCompareMode.STRICT));
  }

  @Test
  void enforcesTheBatchSize() throws Exception {
    var ticket = validTicket();
    send(URL + ":batch", Map.of("tickets", java.util.Collections.nCopies(100, ticket)))
        .andExpect(status().isOk())
        .andExpect(response -> assertThat(body(response).get("results")).hasSize(100));
    String message = "must contain between 1 and 100 tickets";
    expectFieldError(
        send(URL + ":batch", Map.of("tickets", java.util.Collections.nCopies(101, ticket))),
        "tickets",
        message);
    expectFieldError(send(URL + ":batch", Map.of("tickets", List.of())), "tickets", message);
    expectFieldError(send(URL + ":batch", Map.of()), "tickets", "must not be null");
  }
}
