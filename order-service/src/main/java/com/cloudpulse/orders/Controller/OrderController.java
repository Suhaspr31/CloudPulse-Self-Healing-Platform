package com.cloudpulse.orders.Controller;

import com.cloudpulse.orders.Entity.Order;
import com.cloudpulse.orders.Service.OrderService;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("api/orders")
public class OrderController {

    private final OrderService service;

    public OrderController(OrderService service){
        this.service=service;
    }

    @PostMapping
    public Order create(@RequestBody Order order){
        return service.create(order);
    }

    @GetMapping
    public List<Order> getAll(){
        return service.getAll();
    }

    @GetMapping("/{id}")
    public Order getById(@PathVariable Long id){
        return service.getById(id);
    }

    @PutMapping("/{id}/status")
    public Order updateStatus(@PathVariable Long id, @RequestParam String status){
        return service.updateStatus(id,status);
    }
}
