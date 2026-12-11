# 後端的映像檔：先用 Maven 編譯，再放進只有 Java 執行環境的小映像檔
# 一般用法在專案根目錄：docker compose --profile app up -d --build（見 docker-compose.yml）
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /src
COPY pom.xml .
COPY src ./src
RUN mvn -q -B -DskipTests package

FROM eclipse-temurin:17-jre
WORKDIR /app
COPY --from=build /src/target/campus-match-1.0.0.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
