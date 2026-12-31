FROM maven:3.9-eclipse-temurin-25 AS builder

WORKDIR /build

COPY pom.xml .
RUN mvn dependency:go-offline

COPY src ./src

RUN mvn clean package -DskipTests

FROM eclipse-temurin:25-jre

WORKDIR /app

# Apply available operating system security updates
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Remove unused Pebble binary containing vulnerable Go dependencies
RUN rm -f /usr/bin/pebble && test ! -e /usr/bin/pebble

# Run the application as a non-root user
RUN groupadd -r spring && \
    useradd -r -g spring spring

COPY --from=builder /build/target/*.jar app.jar

USER spring

EXPOSE 8080

ENTRYPOINT ["java", \
    "-XX:MaxRAMPercentage=60.0", \
    "-jar", "app.jar"]
