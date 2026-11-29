FROM maven:3.9-eclipse-temurin-25 AS builder

WORKDIR /build

COPY pom.xml .
RUN mvn dependency:go-offline

COPY src ./src

RUN mvn clean package -DskipTests

FROM eclipse-temurin:25-jre

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/* && \
    groupadd -r spring && \
    useradd -r -g spring spring

COPY --from=builder /build/target/*.jar app.jar

USER spring

EXPOSE 8080

ENTRYPOINT ["java", \
    "-XX:MaxRAMPercentage=60.0", \
    "-jar", "app.jar"]
