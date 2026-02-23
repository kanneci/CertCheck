FROM alpine:3.19

# Install required packages
RUN apk add --no-cache \
    bash \
    openssl \
    curl \
    jq \
    tzdata \
    mailx \
    ca-certificates

# Create app directory
WORKDIR /app

# Copy scripts
COPY scripts/*.sh /app/scripts/
COPY certcheck.sh /app/
COPY config/*.conf /app/config/

# Make scripts executable
RUN chmod +x /app/*.sh /app/scripts/*.sh

# Create data and logs directories
RUN mkdir -p /app/data /app/logs /app/data/history /app/data/certs

# Set environment
ENV TZ=UTC
ENV CHECK_INTERVAL=3600

# Expose volume for data persistence
VOLUME ["/app/data", "/app/logs"]

# Default command
CMD ["/app/certcheck.sh", "monitor"]

# Build:
#   docker build -t certcheck .
#
# Run:
#   docker run -d \
#     -v ./data:/app/data \
#     -v ./logs:/app/logs \
#     -v ./config:/app/config \
#     --name certcheck \
#     certcheck
#
# Or with environment variables:
#   docker run -d \
#     -e CHECK_INTERVAL=7200 \
#     -v ./data:/app/data \
#     --name certcheck \
#     certcheck
