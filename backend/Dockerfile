# Base images come from the team registry on the VPS. Elsewhere, build with
#   docker build --build-arg REGISTRY= .
ARG REGISTRY=10.3.11.234:5000/

FROM ${REGISTRY}golang:1.27-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/kotobana-api ./cmd/api

# Static binary; CA certificates are for Google's tokeninfo endpoint.
FROM scratch
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /out/kotobana-api /kotobana-api
USER 65534:65534
EXPOSE 8080
ENTRYPOINT ["/kotobana-api"]
