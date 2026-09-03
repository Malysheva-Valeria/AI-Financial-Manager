"""
Manual login flow check against a locally running backend.
Run: python scripts/manual/login_flow_check.py (with `uvicorn` running on :8000)
"""
import requests

url = "http://localhost:8000/api/v1/auth/login/access-token"
data = {
    "username": "test@example.com",
    "password": "password"
}

try:
    # We might need to register first, let's try login:
    response = requests.post(url, data=data)
    if response.status_code == 200:
        print("Login Success!")
        print(response.json())
    else:
        print(f"Login failed with status {response.status_code}")
        print(response.text)

        print("\nAttempting to register this user first...")
        reg_url = "http://localhost:8000/api/v1/auth/register"
        reg_data = {
            "email": "test@example.com",
            "password": "password",
            "full_name": "Test User"
        }
        reg_res = requests.post(reg_url, json=reg_data)
        if reg_res.status_code == 200 or reg_res.status_code == 201:
            print("Register Success! Now logging in...")
            response2 = requests.post(url, data=data)
            if response2.status_code == 200:
                print("Login Success!")
                print(response2.json())
        else:
            print("Register failed:", reg_res.text)

except Exception as e:
    print(f"Error: {e}")
