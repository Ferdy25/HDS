FROM golang:1.27-bookworm AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -o /out/hds-api ./cmd/api

FROM debian:bookworm-slim
COPY --from=build /out/hds-api /usr/local/bin/hds-api
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/hds-api"]
