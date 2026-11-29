package com.cloudpulse.orders.Service;

import com.cloudpulse.orders.Entity.Order;
import com.cloudpulse.orders.Repository.OrderRepository;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
public class OrderService {

    private final OrderRepository repository;

    public OrderService(OrderRepository repository){
        this.repository= repository;
    }


    public Order create(Order order) {
        return repository.save(order);
    }

    public List<Order> getAll() {
        return repository.findAll();
    }

    public Order getById(Long id) {
        return repository.findById(id).orElseThrow(()-> new RuntimeException("Order not found"));
    }

    public Order updateStatus(Long id, String status) {
        Order order = getById(id);
        order.setStatus(status);
        return repository.save(order);
    }
}
