"""
Test API for generating VPC Flow Logs and Cloudflare telemetry
Deploy this to ECS Fargate in Account #1 behind Cloudflare
"""

from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import JSONResponse, HTMLResponse
from pydantic import BaseModel
from typing import Optional, Dict, Any
import random
import time
import hashlib
import json
from datetime import datetime
import asyncio

app = FastAPI(
    title="Flow Logs Test API",
    description="API for generating diverse traffic patterns for testing MCP integration",
    version="1.0.0"
)

# Request/Response models
class HealthCheck(BaseModel):
    status: str
    service: str
    timestamp: str

class DataPayload(BaseModel):
    user_id: Optional[str] = None
    action: str
    data: Optional[Dict[str, Any]] = None
    metadata: Optional[Dict[str, Any]] = None

class SearchQuery(BaseModel):
    query: str
    filters: Optional[Dict[str, Any]] = None
    limit: Optional[int] = 10

# Middleware for logging
@app.middleware("http")
async def log_requests(request: Request, call_next):
    start_time = time.time()
    
    # Log request details (will show in CloudWatch and generate flow logs)
    print(f"Request: {request.method} {request.url.path} from {request.client.host}")
    
    response = await call_next(request)
    
    duration = time.time() - start_time
    print(f"Response: {response.status_code} in {duration:.3f}s")
    
    # Add custom headers for testing
    response.headers["X-Response-Time"] = str(duration)
    response.headers["X-Server-Region"] = "us-east-1"
    
    return response

# ========================================
# Basic Endpoints
# ========================================

@app.get("/", response_class=HTMLResponse)
async def root():
    """Root endpoint with HTML response"""
    return """
    <html>
        <head>
            <title>Flow Logs Test API</title>
        </head>
        <body>
            <h1>Flow Logs Test API</h1>
            <p>This API generates traffic for testing VPC Flow Logs and Cloudflare integration.</p>
            <ul>
                <li><a href="/docs">API Documentation</a></li>
                <li><a href="/health">Health Check</a></li>
            </ul>
        </body>
    </html>
    """

@app.get("/health", response_model=HealthCheck)
async def health_check():
    """Health check endpoint"""
    return {
        "status": "healthy",
        "service": "test-api",
        "timestamp": datetime.utcnow().isoformat()
    }

# ========================================
# API Endpoints (Generate various patterns)
# ========================================

@app.get("/api/v1/users/{user_id}")
async def get_user(user_id: str):
    """Get user by ID - simulates database lookup"""
    # Randomly return 404 sometimes to generate different response codes
    if random.random() < 0.1:
        raise HTTPException(status_code=404, detail="User not found")
    
    # Simulate varying response times
    await asyncio.sleep(random.uniform(0.01, 0.3))
    
    return {
        "user_id": user_id,
        "username": f"user_{user_id}",
        "email": f"user_{user_id}@example.com",
        "created_at": datetime.utcnow().isoformat(),
        "last_login": datetime.utcnow().isoformat(),
        "status": "active"
    }

@app.post("/api/v1/data")
async def post_data(payload: DataPayload):
    """Accept data payload - simulates data ingestion"""
    # Process the data (generate some CPU usage)
    data_hash = hashlib.sha256(json.dumps(payload.dict()).encode()).hexdigest()
    
    # Randomly simulate processing errors
    if random.random() < 0.05:
        raise HTTPException(status_code=500, detail="Internal processing error")
    
    return {
        "success": True,
        "data_id": data_hash[:16],
        "processed_at": datetime.utcnow().isoformat(),
        "processing_time_ms": random.randint(10, 200)
    }

@app.post("/api/v1/search")
async def search(query: SearchQuery):
    """Search endpoint - simulates database queries"""
    # Simulate search processing
    await asyncio.sleep(random.uniform(0.05, 0.5))
    
    # Generate mock results
    results = []
    for i in range(min(query.limit, random.randint(0, 20))):
        results.append({
            "id": f"result_{i}",
            "score": random.random(),
            "title": f"Result for '{query.query}' #{i}",
            "timestamp": datetime.utcnow().isoformat()
        })
    
    return {
        "query": query.query,
        "total_results": len(results),
        "results": results,
        "took_ms": random.randint(20, 500)
    }

@app.get("/api/v1/download/{file_id}")
async def download_file(file_id: str):
    """Simulate file download - generates larger response"""
    # Generate random binary data (simulated file)
    file_size = random.randint(1024, 1024 * 100)  # 1KB to 100KB
    content = bytes(random.randint(0, 255) for _ in range(file_size))
    
    return Response(
        content=content,
        media_type="application/octet-stream",
        headers={
            "Content-Disposition": f"attachment; filename={file_id}.bin",
            "Content-Length": str(file_size)
        }
    )

# ========================================
# Security Test Endpoints
# ========================================

@app.get("/api/v1/admin/users")
async def admin_endpoint(token: Optional[str] = None):
    """Admin endpoint - tests authentication"""
    if not token or token != "valid-token":
        raise HTTPException(status_code=403, detail="Forbidden")
    
    return {"users": ["admin1", "admin2"], "count": 2}

@app.post("/api/v1/login")
async def login(username: str, password: str):
    """Login endpoint - generates auth-related traffic"""
    # Simulate brute force attempts
    if username == "admin" and password == "admin":
        return {"token": "valid-token", "expires_in": 3600}
    
    # Randomly return different error codes
    if random.random() < 0.5:
        raise HTTPException(status_code=401, detail="Invalid credentials")
    else:
        raise HTTPException(status_code=429, detail="Too many attempts")

# ========================================
# Rate Limit Test Endpoints
# ========================================

@app.get("/api/v1/rate-limit-test")
async def rate_limit_test():
    """Endpoint for testing rate limiting"""
    return {
        "message": "This endpoint is for rate limit testing",
        "timestamp": datetime.utcnow().isoformat(),
        "random_value": random.randint(1, 1000)
    }

# ========================================
# Error Simulation Endpoints
# ========================================

@app.get("/api/v1/random-error")
async def random_error():
    """Randomly returns different HTTP status codes"""
    status_codes = [200, 201, 400, 401, 403, 404, 429, 500, 502, 503]
    weights = [40, 10, 5, 5, 5, 10, 5, 5, 5, 10]
    
    status = random.choices(status_codes, weights=weights)[0]
    
    if status < 400:
        return JSONResponse(
            status_code=status,
            content={"message": "Success", "status": status}
        )
    else:
        raise HTTPException(
            status_code=status,
            detail=f"Simulated error with status {status}"
        )

@app.get("/api/v1/timeout")
async def timeout_endpoint(delay: Optional[float] = None):
    """Simulates slow responses"""
    if delay is None:
        delay = random.uniform(0.1, 5.0)
    
    await asyncio.sleep(delay)
    
    return {
        "message": "Response after delay",
        "delay_seconds": delay,
        "timestamp": datetime.utcnow().isoformat()
    }

# ========================================
# WebSocket Endpoint (for persistent connections)
# ========================================

from fastapi import WebSocket
import asyncio

@app.websocket("/ws")
async def websocket_endpoint(websocket: WebSocket):
    """WebSocket for testing persistent connections"""
    await websocket.accept()
    try:
        while True:
            # Send periodic messages
            await websocket.send_json({
                "type": "ping",
                "timestamp": datetime.utcnow().isoformat(),
                "data": random.random()
            })
            await asyncio.sleep(5)
    except Exception:
        pass
    finally:
        await websocket.close()

# ========================================
# Metrics Endpoint
# ========================================

request_count = 0

@app.get("/metrics")
async def metrics():
    """Prometheus-style metrics endpoint"""
    global request_count
    request_count += 1
    
    return Response(
        content=f"""# HELP http_requests_total Total HTTP requests
# TYPE http_requests_total counter
http_requests_total {request_count}
# HELP up Target is up
# TYPE up gauge
up 1
""",
        media_type="text/plain"
    )

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8080)