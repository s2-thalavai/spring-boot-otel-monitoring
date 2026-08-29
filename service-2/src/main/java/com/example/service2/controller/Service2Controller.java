package com.example.service2.controller;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;

@RestController
@RequestMapping("/api")
public class Service2Controller {

    private static final Logger logger = LoggerFactory.getLogger(Service2Controller.class);
    private final Counter service2HelloCounter;
    private final Counter service2ProcessCounter;

    public Service2Controller(MeterRegistry meterRegistry) {
        this.service2HelloCounter = Counter.builder("service2_hello_total")
                .description("Total number of /hello calls on service-2")
                .register(meterRegistry);
        this.service2ProcessCounter = Counter.builder("service2_process_total")
                .description("Total number of /process calls on service-2")
                .register(meterRegistry);
    }

    @GetMapping("/hello")
    public ResponseEntity<String> hello() {
        logger.info("service-2 /hello called");
        service2HelloCounter.increment();
        return ResponseEntity.ok("hello from service-2");
    }

    @GetMapping("/process")
    public ResponseEntity<String> process() {
        logger.info("service-2 processing request");
        service2ProcessCounter.increment();
        return ResponseEntity.ok("processed @" + Instant.now());
    }
}


