package com.example.service1.controller;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.web.client.RestTemplateBuilder;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestTemplate;

@RestController
@RequestMapping("/api")
public class Service1Controller {

    private static final Logger logger = LoggerFactory.getLogger(Service1Controller.class);

    private final RestTemplate restTemplate;
    private final String service2BaseUrl;
    private final Counter service1HelloCounter;
    private final Counter service1CallsCounter;

    public Service1Controller(@Value("${service2.baseUrl:http://localhost:8082}") String service2BaseUrl,
                              RestTemplateBuilder restTemplateBuilder,
                              MeterRegistry meterRegistry) {
        this.service2BaseUrl = service2BaseUrl;
        this.restTemplate = restTemplateBuilder.build();
        this.service1HelloCounter = Counter.builder("service1_hello_total")
                .description("Total number of /hello calls on service-1")
                .register(meterRegistry);
        this.service1CallsCounter = Counter.builder("service1_calls_service2_total")
                .description("Total number of calls from service-1 to service-2")
                .register(meterRegistry);
    }

    @GetMapping("/hello")
    public ResponseEntity<String> hello() {
        logger.info("service-1 /hello called");
        service1HelloCounter.increment();
        return ResponseEntity.ok("hello from service-1");
    }

    @GetMapping("/call-service-2")
    public ResponseEntity<String> callService2() {
        logger.info("service-1 calling service-2 /process");
        service1CallsCounter.increment();

        String url = service2BaseUrl + "/api/process";
        String response = restTemplate.getForObject(url, String.class);
        return ResponseEntity.ok("service-1 got: " + response);
    }
}


