FROM golang:1.25-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY main.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /notes .

FROM alpine:3.22 AS runtime
WORKDIR /app
COPY --from=build /notes /app/notes
USER 10001:10001
EXPOSE 8080
CMD ["/app/notes"]
