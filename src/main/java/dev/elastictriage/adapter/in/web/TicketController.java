package dev.elastictriage.adapter.in.web;

import dev.elastictriage.application.ClassifyTicketUseCase;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.media.Content;
import io.swagger.v3.oas.annotations.media.ExampleObject;
import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import jakarta.validation.Validator;
import java.util.Comparator;
import java.util.List;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
@Tag(name = "Tickets")
public class TicketController {

  private final ClassifyTicketUseCase classifyTicket;
  private final Validator validator;

  public TicketController(ClassifyTicketUseCase classifyTicket, Validator validator) {
    this.classifyTicket = classifyTicket;
    this.validator = validator;
  }

  @Operation(
      summary = "Classify a support ticket",
      requestBody =
          @io.swagger.v3.oas.annotations.parameters.RequestBody(
              required = true,
              content =
                  @Content(
                      mediaType = MediaType.APPLICATION_JSON_VALUE,
                      schema = @Schema(implementation = TicketRequest.class),
                      examples =
                          @ExampleObject(
                              name = "billing",
                              value =
                                  """
                                  {"id": "T-001", "subject": "Facture en double", \
                                  "body": "J'ai été débité deux fois ce mois-ci"}\
                                  """))))
  @ApiResponse(
      responseCode = "200",
      description = "Ticket classified",
      content =
          @Content(
              mediaType = MediaType.APPLICATION_JSON_VALUE,
              schema = @Schema(implementation = TicketResponse.class),
              examples =
                  @ExampleObject(
                      name = "billing",
                      value =
                          """
                          {"id": "T-001", "category": "BILLING", "confidence": 1.0, \
                          "matchedRules": ["facture", "debite"], "rulesetVersion": "2026.12.1"}\
                          """)))
  @ApiResponse(
      responseCode = "400",
      description = "Invalid ticket or malformed JSON",
      content =
          @Content(
              mediaType = MediaType.APPLICATION_PROBLEM_JSON_VALUE,
              schema = @Schema(implementation = ProblemDetail.class),
              examples =
                  @ExampleObject(
                      name = "validation",
                      value =
                          """
                          {"type": "urn:elastic-triage:problem:validation", \
                          "title": "Invalid ticket", "status": 400, \
                          "detail": "One or more fields are invalid", \
                          "instance": "/api/v1/tickets/classify", \
                          "errors": [{"field": "subject", "message": "must not be blank"}]}\
                          """)))
  @ApiResponse(
      responseCode = "415",
      description = "Content type other than application/json",
      content =
          @Content(
              mediaType = MediaType.APPLICATION_PROBLEM_JSON_VALUE,
              schema = @Schema(implementation = ProblemDetail.class)))
  @PostMapping(
      path = {"/api/v1/tickets/classify", "/tickets/classify"},
      consumes = MediaType.APPLICATION_JSON_VALUE,
      produces = MediaType.APPLICATION_JSON_VALUE)
  public TicketResponse classify(@Valid @RequestBody TicketRequest request) {
    return TicketResponse.of(request.id(), classifyTicket.classify(request.toTicket()));
  }

  @Operation(
      summary = "Classify up to 100 tickets",
      description = "Results keep the order of the tickets; an invalid ticket gets its own errors.",
      requestBody =
          @io.swagger.v3.oas.annotations.parameters.RequestBody(
              required = true,
              content =
                  @Content(
                      mediaType = MediaType.APPLICATION_JSON_VALUE,
                      schema = @Schema(implementation = BatchRequest.class),
                      examples =
                          @ExampleObject(
                              name = "two tickets",
                              value =
                                  """
                                  {"tickets": [{"id": "T-001", "subject": "Facture", \
                                  "body": "Double"}, {"id": "T-002", "body": "Bonjour"}]}\
                                  """))))
  @PostMapping(
      path = "/api/v1/tickets/classify:batch",
      consumes = MediaType.APPLICATION_JSON_VALUE,
      produces = MediaType.APPLICATION_JSON_VALUE)
  public BatchResponse classifyBatch(@Valid @RequestBody BatchRequest request) {
    return new BatchResponse(request.tickets().stream().map(this::classifyItem).toList());
  }

  private BatchResponse.Item classifyItem(TicketRequest ticket) {
    if (ticket == null) {
      return BatchResponse.Item.of(List.of(new FieldProblem("ticket", "must not be null")));
    }
    List<FieldProblem> errors =
        validator.validate(ticket).stream()
            .map(v -> new FieldProblem(v.getPropertyPath().toString(), v.getMessage()))
            .sorted(Comparator.comparing(FieldProblem::field).thenComparing(FieldProblem::message))
            .toList();
    return errors.isEmpty()
        ? BatchResponse.Item.of(classify(ticket))
        : BatchResponse.Item.of(errors);
  }
}
