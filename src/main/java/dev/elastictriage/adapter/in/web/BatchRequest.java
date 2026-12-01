package dev.elastictriage.adapter.in.web;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.util.List;

/** Tickets are validated one by one, so that an invalid ticket does not reject the batch. */
public record BatchRequest(
    @NotNull(message = "must not be null")
        @Size(min = 1, max = 100, message = "must contain between {min} and {max} tickets")
        List<TicketRequest> tickets) {}
