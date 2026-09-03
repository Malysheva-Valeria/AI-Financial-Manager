#!/usr/bin/env python3
"""
Script to generate a secure Fernet encryption key.
Run this script and copy the output to your .env file as ENCRYPTION_KEY.
"""
from cryptography.fernet import Fernet

def generate_key():
    key = Fernet.generate_key()
    print(f"\nYour new ENCRYPTION_KEY:\n{key.decode()}\n")
    print("Add this to your backend/.env file.")

if __name__ == "__main__":
    generate_key()
