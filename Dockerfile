# syntax=docker/dockerfile:1

FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

COPY src/ClosetMind.Application/ClosetMind.Application.csproj src/ClosetMind.Application/
COPY src/ClosetMind.Infrastructure/ClosetMind.Infrastructure.csproj src/ClosetMind.Infrastructure/
COPY src/ClosetMind.Api/ClosetMind.Api.csproj src/ClosetMind.Api/
RUN dotnet restore src/ClosetMind.Api/ClosetMind.Api.csproj

COPY src/ src/
RUN dotnet publish src/ClosetMind.Api/ClosetMind.Api.csproj \
    -c Release \
    -o /app/publish \
    --no-restore \
    /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS final
WORKDIR /app

COPY --from=build /app/publish ./

ENV ASPNETCORE_ENVIRONMENT=Production \
    ASPNETCORE_HTTP_PORTS="" \
    PORT=8080

EXPOSE 8080
USER $APP_UID

ENTRYPOINT ["sh", "-c", "export ASPNETCORE_URLS=\"http://+:${PORT:-8080}\" && exec dotnet ClosetMind.Api.dll"]
