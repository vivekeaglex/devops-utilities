# Runs the prebuilt coBank deployable (app.jar + static/) in a container.
# Build from the unzipped package folder:  docker build -t cobank .
# Run:  docker run -d -p 9001:9001 --env-file .env cobank
FROM eclipse-temurin:21-jre

WORKDIR /app
COPY app.jar /app/app.jar
COPY static /app/static

ENV SERVER_PORT=9001
EXPOSE 9001

ENTRYPOINT ["sh", "-c", "exec java -XX:+UseContainerSupport -jar /app/app.jar --server.port=${SERVER_PORT} --spring.web.resources.static-locations=file:/app/static/"]
