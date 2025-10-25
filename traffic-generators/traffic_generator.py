"""
Lambda Traffic Generator for Multi-Region Testing
Uses urllib3 (native to Lambda) instead of requests

Security: Includes x-kriot-auth header for legitimate traffic patterns
"""

import json
import random
import time
import os
import boto3
import urllib3
import uuid
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime
from typing import Dict, Any, List


# Configuration from environment variables
API_ENDPOINT = os.environ.get('API_ENDPOINT', 'https://your-api.yourdomain.com')
REGION = os.environ.get('AWS_REGION', 'us-west-2')
TRAFFIC_PROFILE = os.environ.get('TRAFFIC_PROFILE', 'normal')
ENABLE_CLOUDWATCH_METRICS = os.environ.get('ENABLE_CLOUDWATCH_METRICS', 'true').lower() == 'true'
AUTH_HEADER = os.environ.get('AUTH_HEADER', 'test123')

# CloudWatch client for custom metrics
cloudwatch = boto3.client('cloudwatch')

# Create urllib3 PoolManager
http = urllib3.PoolManager(
    timeout=urllib3.Timeout(connect=5.0, read=10.0),
    retries=urllib3.Retry(total=2, backoff_factor=0.3)
)

class TrafficGenerator:
    """Generate various traffic patterns to test the API"""
    
    def __init__(self, base_url: str, region: str):
        self.base_url = base_url.rstrip('/')
        self.region = region
        self.request_id = str(uuid.uuid4())
        self.metrics = {
            'total_requests': 0,
            'successful_requests': 0,
            'failed_requests': 0,
            'total_bytes': 0,
            'response_times': []
        }
    
    def get_random_user_agent(self) -> str:
        """Generate random user agent for diversity"""
        agents = [
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36',
            'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36',
            'Mozilla/5.0 (iPhone; CPU iPhone OS 14_0 like Mac OS X) AppleWebKit/605.1.15',
            'python-urllib3/2.0',
            'curl/7.68.0',
            'bot/1.0'
        ]
        return random.choice(agents)
    
    def _make_request(self, method: str, path: str, data: Dict = None, 
                     json_data: Dict = None, add_auth: bool = False) -> Dict[str, Any]:
        """
        Make HTTP request and track metrics
        
        Args:
            method: HTTP method (GET, POST, etc.)
            path: API endpoint path
            data: Form data for POST requests
            json_data: JSON data for POST requests
            add_auth: If True, adds x-kriot-auth header for legitimate traffic
        """
        url = f"{self.base_url}{path}"
        start_time = time.time()
        
        headers = {
            'User-Agent': self.get_random_user_agent(),
            'X-Client-Region': self.region,
            'X-Request-ID': str(uuid.uuid4())
        }
        
        # Add authentication header for legitimate traffic patterns
        if add_auth:
            headers['x-kriot-auth'] = AUTH_HEADER
        
        body = None
        if json_data:
            headers['Content-Type'] = 'application/json'
            body = json.dumps(json_data).encode('utf-8')
        elif data:
            headers['Content-Type'] = 'application/x-www-form-urlencoded'
            body = '&'.join([f"{k}={v}" for k, v in data.items()]).encode('utf-8')
        
        try:
            response = http.request(
                method,
                url,
                body=body,
                headers=headers
            )
            
            elapsed = time.time() - start_time
            
            self.metrics['total_requests'] += 1
            if response.status < 400:
                self.metrics['successful_requests'] += 1
            else:
                self.metrics['failed_requests'] += 1
            
            self.metrics['response_times'].append(elapsed)
            self.metrics['total_bytes'] += len(response.data)
            
            return {
                'method': method,
                'url': url,
                'status_code': response.status,
                'response_time': elapsed,
                'bytes': len(response.data),
                'success': response.status < 400
            }
        
        except Exception as e:
            elapsed = time.time() - start_time
            self.metrics['total_requests'] += 1
            self.metrics['failed_requests'] += 1
            
            return {
                'method': method,
                'url': url,
                'status_code': 0,
                'response_time': elapsed,
                'bytes': 0,
                'error': str(e),
                'success': False
            }
    
    def normal_browsing(self) -> Dict[str, Any]:
        """
        Simulate normal user browsing patterns
        All requests include x-kriot-auth header for legitimate traffic
        """
        results = []
        
        # Homepage visit
        results.append(self._make_request('GET', '/', add_auth=True))
        time.sleep(random.uniform(0.5, 2))
        
        # Health check
        results.append(self._make_request('GET', '/health', add_auth=True))
        time.sleep(random.uniform(0.1, 0.5))
        
        # Random user lookups
        for _ in range(random.randint(2, 5)):
            user_id = random.randint(1000, 9999)
            results.append(self._make_request('GET', f'/api/v1/users/{user_id}', add_auth=True))
            time.sleep(random.uniform(0.5, 3))
        
        # Search query
        search_terms = ['test', 'flow', 'logs', 'security', 'network', 'traffic']
        query = random.choice(search_terms)
        results.append(self._make_request('POST', '/api/v1/search', 
                                         json_data={
                                             'query': query,
                                             'limit': random.randint(5, 20)
                                         },
                                         add_auth=True))
        
        return {
            'pattern': 'normal_browsing',
            'requests': results,
            'region': self.region
        }
    
    def api_testing(self) -> Dict[str, Any]:
        """
        Simulate API testing patterns
        All requests include x-kriot-auth header for legitimate testing
        """
        results = []
        
        # Rapid API calls
        endpoints = [
            '/api/v1/users/test123',
            '/api/v1/rate-limit-test',
            '/api/v1/random-error',
            '/metrics'
        ]
        
        for _ in range(random.randint(10, 20)):
            endpoint = random.choice(endpoints)
            results.append(self._make_request('GET', endpoint, add_auth=True))
            time.sleep(random.uniform(0.05, 0.2))
        
        # POST data
        for i in range(random.randint(3, 8)):
            payload = {
                'user_id': f'test_{self.region}_{i}',
                'action': random.choice(['create', 'update', 'delete']),
                'data': {
                    'value': random.randint(1, 1000),
                    'timestamp': datetime.utcnow().isoformat()
                }
            }
            results.append(self._make_request('POST', '/api/v1/data', 
                                             json_data=payload, 
                                             add_auth=True))
            time.sleep(random.uniform(0.1, 0.5))
        
        return {
            'pattern': 'api_testing',
            'requests': results,
            'region': self.region
        }
    
    def simulated_attack(self) -> Dict[str, Any]:
        """
        Simulate attack patterns (for WAF testing)
        NO authentication header - these should be blocked by WAF
        """
        results = []
        
        # Brute force attempt - should trigger WAF challenge
        for i in range(random.randint(5, 10)):
            results.append(self._make_request('POST', '/api/v1/login', 
                data={'username': 'admin', 'password': f'pass{i}'}))
            time.sleep(0.01)
        
        # SQL injection attempts - should be blocked by Cloudflare managed rules
        injection_patterns = [
            "' OR '1'='1",
            "'; DROP TABLE users; --",
            "admin' --",
            "1' UNION SELECT * FROM users--"
        ]
        
        for pattern in injection_patterns[:random.randint(1, 3)]:
            results.append(self._make_request('GET', f'/api/v1/users/{pattern}'))
        
        # XSS attempts - should be blocked by Cloudflare managed rules
        xss_payloads = [
            "<script>alert('XSS')</script>",
            "<img src=x onerror=alert('XSS')>",
            "javascript:alert('XSS')"
        ]
        
        for payload in xss_payloads[:random.randint(1, 2)]:
            results.append(self._make_request('POST', '/api/v1/search', 
                json_data={'query': payload}))
        
        # Rate limit testing - should trigger rate limiting blocks
        for _ in range(random.randint(20, 50)):
            results.append(self._make_request('GET', '/api/v1/rate-limit-test'))
        
        return {
            'pattern': 'simulated_attack',
            'requests': results,
            'region': self.region
        }
    
    def download_simulation(self) -> Dict[str, Any]:
        """
        Simulate file downloads
        NO authentication header - downloads should be public
        """
        results = []
        
        for i in range(random.randint(2, 5)):
            file_id = f"file_{uuid.uuid4().hex[:8]}"
            results.append(self._make_request('GET', f'/api/v1/download/{file_id}'))
            time.sleep(random.uniform(1, 3))
        
        return {
            'pattern': 'download_simulation',
            'requests': results,
            'region': self.region
        }
    
    def mixed_traffic(self) -> Dict[str, Any]:
        """
        Mix of all traffic patterns
        - normal_browsing: WITH auth header
        - api_testing: WITH auth header
        - download_simulation: WITHOUT auth header
        - simulated_attack: WITHOUT auth header (occasionally)
        """
        all_results = []
        
        # Run different patterns with threads
        with ThreadPoolExecutor(max_workers=3) as executor:
            futures = [
                executor.submit(self.normal_browsing),
                executor.submit(self.api_testing),
                executor.submit(self.download_simulation)
            ]
            
            # Occasionally add attack pattern
            if random.random() < 0.1:
                futures.append(executor.submit(self.simulated_attack))
            
            for future in as_completed(futures):
                result = future.result()
                all_results.append(result)
        
        return {
            'pattern': 'mixed_traffic',
            'sub_patterns': all_results,
            'region': self.region
        }
    
    def publish_metrics(self):
        """Publish custom metrics to CloudWatch"""
        if not ENABLE_CLOUDWATCH_METRICS:
            return
        
        try:
            cloudwatch.put_metric_data(
                Namespace='TrafficGenerator',
                MetricData=[
                    {
                        'MetricName': 'TotalRequests',
                        'Value': self.metrics['total_requests'],
                        'Unit': 'Count',
                        'Dimensions': [
                            {'Name': 'Region', 'Value': self.region},
                            {'Name': 'Profile', 'Value': TRAFFIC_PROFILE}
                        ]
                    },
                    {
                        'MetricName': 'SuccessfulRequests',
                        'Value': self.metrics['successful_requests'],
                        'Unit': 'Count',
                        'Dimensions': [
                            {'Name': 'Region', 'Value': self.region},
                            {'Name': 'Profile', 'Value': TRAFFIC_PROFILE}
                        ]
                    },
                    {
                        'MetricName': 'FailedRequests',
                        'Value': self.metrics['failed_requests'],
                        'Unit': 'Count',
                        'Dimensions': [
                            {'Name': 'Region', 'Value': self.region},
                            {'Name': 'Profile', 'Value': TRAFFIC_PROFILE}
                        ]
                    },
                    {
                        'MetricName': 'TotalBytes',
                        'Value': self.metrics['total_bytes'],
                        'Unit': 'Bytes',
                        'Dimensions': [
                            {'Name': 'Region', 'Value': self.region},
                            {'Name': 'Profile', 'Value': TRAFFIC_PROFILE}
                        ]
                    }
                ]
            )
            
            if self.metrics['response_times']:
                avg_response_time = sum(self.metrics['response_times']) / len(self.metrics['response_times'])
                cloudwatch.put_metric_data(
                    Namespace='TrafficGenerator',
                    MetricData=[
                        {
                            'MetricName': 'AverageResponseTime',
                            'Value': avg_response_time,
                            'Unit': 'Seconds',
                            'Dimensions': [
                                {'Name': 'Region', 'Value': self.region},
                                {'Name': 'Profile', 'Value': TRAFFIC_PROFILE}
                            ]
                        }
                    ]
                )
        except Exception as e:
            print(f"Error publishing metrics: {str(e)}")

def lambda_handler(event, context):
    """
    Lambda handler function
    
    Environment Variables:
    - API_ENDPOINT: Target API endpoint URL
    - TRAFFIC_PROFILE: Type of traffic to generate
    - AWS_REGION: Current Lambda region
    """
    
    print(f"Traffic Generator started in {REGION}")
    print(f"Target endpoint: {API_ENDPOINT}")
    print(f"Traffic profile: {TRAFFIC_PROFILE}")
    
    generator = TrafficGenerator(API_ENDPOINT, REGION)
    
    # Execute traffic pattern based on profile
    try:
        if TRAFFIC_PROFILE == 'normal':
            result = generator.normal_browsing()
        elif TRAFFIC_PROFILE == 'aggressive':
            result = generator.api_testing()
        elif TRAFFIC_PROFILE == 'attack':
            result = generator.simulated_attack()
        elif TRAFFIC_PROFILE == 'download':
            result = generator.download_simulation()
        else:  # mixed
            result = generator.mixed_traffic()
        
        # Publish metrics to CloudWatch
        generator.publish_metrics()
        
        # Log summary
        summary = {
            'region': REGION,
            'profile': TRAFFIC_PROFILE,
            'total_requests': generator.metrics['total_requests'],
            'successful_requests': generator.metrics['successful_requests'],
            'failed_requests': generator.metrics['failed_requests'],
            'total_bytes': generator.metrics['total_bytes'],
            'execution_time': context.get_remaining_time_in_millis() / 1000 if context else 0
        }
        
        print(f"Traffic generation complete: {json.dumps(summary)}")
        
        return {
            'statusCode': 200,
            'body': json.dumps(summary)
        }
    
    except Exception as e:
        print(f"Error generating traffic: {str(e)}")
        return {
            'statusCode': 500,
            'body': json.dumps({'error': str(e)})
        }
